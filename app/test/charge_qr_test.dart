import 'dart:async';

import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/features/charge/charge_qr_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'support/fakes.dart';

void main() {
  setUpAll(setUpFonts);

  Future<TestApp> openQr(
    WidgetTester tester,
    Charge c, {
    Brightness brightness = Brightness.light,
  }) async {
    final app = TestApp(charges: FakeCharges(current: c));
    await app.open(
      tester,
      route: Routes.chargeQr(c.id),
      brightness: brightness,
    );
    return app;
  }

  const simulate = 'Simular pago del cliente';

  testWidgets('el botón de simular solo aparece en un cobro simulado', (
    tester,
  ) async {
    await openQr(tester, charge());
    expect(find.text(simulate), findsNothing);
    expect(find.text('Copiar código CoDi'), findsOneWidget);
    await close(tester);

    await openQr(tester, charge(simulated: true));
    expect(find.text(simulate), findsOneWidget);
    expect(find.text('Cobro simulado'), findsOneWidget);
    await close(tester);
  });

  for (final b in Brightness.values) {
    testWidgets('QR oscuro sobre blanco, con margen (${b.name})', (
      tester,
    ) async {
      final c = charge();
      await openQr(tester, c, brightness: b);
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      final white = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(ChargeQr),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((white.decoration! as BoxDecoration).color, Colors.white);
      expect(qr.eyeStyle.color, Colors.black);
      expect(qr.dataModuleStyle.color, Colors.black);
      final size = tester.getSize(find.byType(QrImageView));
      expect(size.width, greaterThanOrEqualTo(300));
      // 4 módulos de margen blanco, como pide el estándar.
      final modules = QrValidator.validate(data: c.qrString)
          .qrCode!
          .moduleCount;
      final pad = qr.padding.left;
      expect(pad / ((size.width - pad * 2) / modules), greaterThanOrEqualTo(4));
      await close(tester);
    });
  }

  testWidgets('solo avanza a "Pago recibido" con SUCCEEDED', (tester) async {
    final app = await openQr(tester, charge());
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Pago recibido'), findsNothing);
    final overviews = app.insights.overviews;

    app.charges.current = charge(status: 'SUCCEEDED', paid: [10000]);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('Pago recibido'), findsOneWidget);
    expect(find.text('Venta registrada en tu historial.'), findsOneWidget);

    // Las ventas del inicio se vuelven a pedir.
    app.container.read(routerProvider).go(Routes.home);
    await settle(tester);
    expect(app.insights.overviews, greaterThan(overviews));
    await close(tester);
  });

  testWidgets('avisa que se perdió la conexión y se recupera sola', (
    tester,
  ) async {
    final app = await openQr(tester, charge());
    app.charges.getError = offline;
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.textContaining('Se perdió la conexión'), findsOneWidget);

    app.charges.getError = null;
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.textContaining('Se perdió la conexión'), findsNothing);
    await close(tester);
  });

  testWidgets('avisa aunque la solicitud se quede colgada', (tester) async {
    final app = await openQr(tester, charge());
    app.charges.heldGet = Completer();
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Se perdió la conexión'), findsNothing);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.textContaining('Se perdió la conexión'), findsOneWidget);
    await close(tester);
  });

  testWidgets('en segundo plano se detiene y al volver consulta de inmediato', (
    tester,
  ) async {
    final app = await openQr(tester, charge());
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final before = app.charges.gets;
    await tester.pump(const Duration(seconds: 30));
    expect(app.charges.gets, before);

    app.charges.current = charge(status: 'SUCCEEDED', paid: [10000]);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Pago recibido'), findsOneWidget);
    await close(tester);
  });

  testWidgets('al cerrar la pantalla deja de consultar', (tester) async {
    final app = await openQr(tester, charge());
    await close(tester);
    final before = app.charges.gets;
    await tester.pump(const Duration(seconds: 20));
    expect(app.charges.gets, before);
  });

  testWidgets('una respuesta vieja no deshace la cancelación', (tester) async {
    final app = await openQr(tester, charge(simulated: true));
    final old = app.charges.heldGet = Completer<Charge>();
    await tester.pump(const Duration(seconds: 2));
    app.charges.onCancel = () => charge(
      status: 'CANCELLED',
      reason: 'cancelled_by_user',
      simulated: true,
    );
    await tester.ensureVisible(find.text('Cancelar cobro'));
    await settle(tester);
    await tester.tap(find.text('Cancelar cobro'));
    await settle(tester);
    await tester.tap(find.text('Cancelar cobro').last);
    await settle(tester);
    old.complete(charge(simulated: true));
    await settle(tester);
    expect(find.text(simulate), findsNothing);
    expect(find.text('Nuevo cobro'), findsOneWidget);
    await close(tester);
  });

  testWidgets('un pago después de cancelar se detecta en la pantalla', (
    tester,
  ) async {
    final app = await openQr(
      tester,
      charge(status: 'CANCELLED', reason: 'cancelled_by_user'),
    );
    expect(find.textContaining('revisa tu banco'), findsOneWidget);
    app.charges.current = charge(
      status: 'SUCCEEDED',
      reason: 'paid_after_cancel',
      paid: [10000],
      flags: ['paid_after_cancel'],
    );
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('Pago recibido'), findsOneWidget);
    expect(find.textContaining('después de que el cobro'), findsOneWidget);
    await close(tester);
  });

  testWidgets('pago parcial: muestra recibido y faltante, y se completa', (
    tester,
  ) async {
    final app = await openQr(
      tester,
      charge(reason: 'partial_payment', paid: [4000]),
    );
    expect(
      find.textContaining(r'pagó $40.00 de $100.00. Faltan $60.00'),
      findsOneWidget,
    );
    expect(find.text('Pago parcial'), findsOneWidget);
    final fade = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byType(ChargeQr),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(fade.opacity, 1);

    app.charges.current = charge(status: 'SUCCEEDED', paid: [4000, 6000]);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('Pago recibido'), findsOneWidget);
    await close(tester);
  });

  testWidgets('venció con pago parcial: pide cobrar lo que falta aparte', (
    tester,
  ) async {
    await openQr(
      tester,
      charge(status: 'CANCELLED', reason: 'partial_payment', paid: [4000]),
    );
    expect(
      find.textContaining(r'pagó $40.00 de $100.00. Faltan $60.00'),
      findsOneWidget,
    );
    expect(find.textContaining('con un cobro nuevo'), findsOneWidget);
    expect(find.textContaining('cuando llegue el resto'), findsNothing);
    expect(find.text('Nuevo cobro'), findsOneWidget);
    await close(tester);
  });

  testWidgets('vencido sin verificar: lo dice y sigue atento', (tester) async {
    final app = await openQr(
      tester,
      charge(
        status: 'CANCELLED',
        reason: 'expired_unverified',
        expiresIn: const Duration(hours: -1),
      ),
    );
    expect(find.text('Por verificar'), findsOneWidget);
    expect(find.textContaining('no pudimos confirmar con Pey'), findsOneWidget);
    app.charges.current = charge(
      status: 'SUCCEEDED',
      paid: [10000],
      flags: ['paid_after_cancel'],
      reason: 'paid_after_cancel',
    );
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('Pago recibido'), findsOneWidget);
    await close(tester);
  });

  testWidgets('un motivo desconocido muestra un texto neutral', (tester) async {
    await openQr(tester, charge(status: 'CANCELLED', reason: 'algo_nuevo'));
    expect(find.text('Cancelado'), findsOneWidget);
    expect(find.textContaining('Sin más detalles'), findsOneWidget);
    expect(find.textContaining('algo_nuevo'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('éxito con pago de más avisa la diferencia', (tester) async {
    final app = TestApp(
      charges: FakeCharges(
        current: charge(
          status: 'SUCCEEDED',
          reason: 'extra_payment',
          paid: [10000, 10000],
          flags: ['extra_payment'],
        ),
      ),
    );
    await app.open(tester, route: Routes.chargeSuccess('c1'));
    expect(find.textContaining(r'Recibiste $100.00 más'), findsOneWidget);
    await close(tester);
  });

  testWidgets('abrir la dirección de éxito de un cobro sin pagar no miente', (
    tester,
  ) async {
    final app = TestApp(charges: FakeCharges(current: charge()));
    await app.open(tester, route: Routes.chargeSuccess('c1'));
    expect(find.text('Pago recibido'), findsNothing);
    expect(find.text('Venta registrada en tu historial.'), findsNothing);
    await close(tester);
  });

  test('ApiException de red se puede reintentar', () {
    expect(const ApiException.network().isTransient, isTrue);
  });
}
