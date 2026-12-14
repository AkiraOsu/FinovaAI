import 'dart:async';

import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/repositories.dart';
import 'package:finova_ai/design/app_frame.dart';
import 'package:finova_ai/features/charge/amount_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  setUpAll(setUpFonts);

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  group('rutas', () {
    testWidgets('abrir /charge/new con sesión llega a Nuevo cobro', (
      tester,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue = Routes.newCharge;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final app = TestApp();
      await app.open(tester);
      expect(find.byType(AmountPage), findsOneWidget);
      // No hay pantalla anterior: cerrar lleva al inicio.
      await tap(tester, find.byTooltip('Cerrar'));
      expect(find.byType(AmountPage), findsNothing);
      expect(find.text('Cobrar'), findsWidgets);
      await close(tester);
    });

    testWidgets('abrir /charge/new sin sesión pide entrar', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = Routes.newCharge;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await TestApp(auth: FakeAuth(signedIn: false)).open(tester);
      expect(find.byType(AmountPage), findsNothing);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await close(tester);
    });

    testWidgets('el aviso de privacidad se lee sin sesión', (tester) async {
      final app = TestApp(auth: FakeAuth(signedIn: false));
      await app.open(tester);
      await tap(tester, find.text('Aviso de privacidad'));
      expect(find.text('Nombre: PENDIENTE'), findsOneWidget);
      expect(find.text('Correo: PENDIENTE'), findsOneWidget);
      expect(find.text('Domicilio: PENDIENTE'), findsOneWidget);
      await tap(tester, find.byTooltip('Atrás'));
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await close(tester);
    });

    testWidgets('también se enlaza desde entrar, registro y perfil', (
      tester,
    ) async {
      for (final (route, signedIn) in [
        (Routes.login, false),
        (Routes.register, false),
        (Routes.profile, true),
      ]) {
        await TestApp(auth: FakeAuth(signedIn: signedIn))
            .open(tester, route: route);
        final link = find.text('Aviso de privacidad');
        await tester.scrollUntilVisible(
          link.last,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tap(tester, link.last);
        expect(find.text('Nombre: PENDIENTE'), findsOneWidget, reason: route);
        await close(tester);
      }
    });
  });

  group('sesión', () {
    testWidgets('una sesión vencida lleva a entrar y lo explica', (
      tester,
    ) async {
      final app = TestApp();
      await app.open(tester);
      app.container.read(apiClientProvider).onSessionExpired!();
      await settle(tester);
      expect(find.textContaining('Tu sesión terminó'), findsOneWidget);
      await close(tester);
    });

    testWidgets('sin red al abrir: explica, reintenta y permite salir', (
      tester,
    ) async {
      final auth = FakeAuth()..restoreError = offline;
      await TestApp(auth: auth).open(tester);
      expect(find.textContaining('arrancando'), findsWidgets);
      expect(find.text('Cerrar sesión'), findsOneWidget);
      auth.restoreError = null;
      await tap(tester, find.text('Reintentar'));
      expect(find.text('Cobrar'), findsWidgets);
      await close(tester);
    });

    testWidgets('el aviso de servidor lento aparece y se quita', (
      tester,
    ) async {
      final app = TestApp();
      await app.open(tester);
      app.slow.value = true;
      await settle(tester);
      expect(
        find.textContaining('El servidor está arrancando'),
        findsOneWidget,
      );
      app.slow.value = false;
      await settle(tester);
      expect(find.textContaining('El servidor está arrancando'), findsNothing);
      await close(tester);
    });
  });

  group('recuperar contraseña', () {
    testWidgets('sin correo configurado lo dice y no pide código', (
      tester,
    ) async {
      final app = TestApp(auth: FakeAuth(signedIn: false)..canDeliver = false);
      await app.open(tester, route: Routes.forgot);
      await tester.enterText(find.byType(TextFormField).first, 'ana@tienda.mx');
      await tap(tester, find.text('Pedir código'));
      expect(find.textContaining('todavía no está disponible'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Guardar contraseña'), findsNothing);
      await close(tester);
    });

    testWidgets('con correo configurado sí pide el código', (tester) async {
      final app = TestApp(auth: FakeAuth(signedIn: false));
      await app.open(tester, route: Routes.forgot);
      await tester.enterText(find.byType(TextFormField).first, 'ana@tienda.mx');
      await tap(tester, find.text('Pedir código'));
      expect(find.text('Guardar contraseña'), findsOneWidget);
      await close(tester);
    });

    testWidgets('desde Perfil no cierra la sesión antes de cambiarla', (
      tester,
    ) async {
      final app = TestApp(auth: FakeAuth()..canDeliver = false);
      await app.open(tester, route: Routes.profile);
      await tester.scrollUntilVisible(
        find.text('Cambiar contraseña'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(tester, find.text('Cambiar contraseña'));
      await tap(tester, find.text('Pedir código'));
      expect(find.textContaining('todavía no está disponible'), findsOneWidget);
      expect(app.auth.logouts, 0);
      await tap(tester, find.text('Volver'));
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      await close(tester);
    });
  });

  group('inicio, historial y metas', () {
    testWidgets('el historial se actualiza cuando entra un pago', (
      tester,
    ) async {
      final app = TestApp(
        charges: FakeCharges(items: [charge()], current: charge()),
        insights: FakeInsights(pending: 1),
      );
      await app.open(tester);
      app.container.read(routerProvider).go(Routes.activity);
      await settle(tester);
      expect(find.text('Esperando pago'), findsWidgets);

      app.charges.items = [
        charge(status: 'SUCCEEDED', paid: [10000]),
      ];
      app.insights
        ..pending = 0
        ..todayCents = 10000;
      await tester.pump(const Duration(seconds: 20));
      await settle(tester);
      expect(find.text('Pagado'), findsWidgets);
      await close(tester);
    });

    testWidgets('sin cobros pendientes el inicio no consulta solo', (
      tester,
    ) async {
      final app = TestApp();
      await app.open(tester);
      final before = app.insights.overviews;
      await tester.pump(const Duration(minutes: 2));
      expect(app.insights.overviews, before);
      await close(tester);
    });

    testWidgets('si falla la actualización conserva las cifras y avisa', (
      tester,
    ) async {
      final app = TestApp(insights: FakeInsights(todayCents: 125000));
      await app.open(tester);
      app.insights.error = offline;
      refreshSalesData(app.container);
      await settle(tester);
      expect(find.textContaining('pueden no estar al día'), findsOneWidget);
      expect(find.text('Actualizar'), findsOneWidget);
      await close(tester);
    });

    testWidgets('cerrar la búsqueda del historial quita el filtro', (
      tester,
    ) async {
      final app = TestApp(charges: FakeCharges(items: [charge()]));
      await app.open(tester);
      app.container.read(routerProvider).go(Routes.activity);
      await settle(tester);
      await tap(tester, find.byTooltip('Buscar'));
      await tester.enterText(find.byType(TextField), 'pan');
      await tester.pump(const Duration(seconds: 1));
      final before = app.charges.lists;
      await tap(tester, find.byTooltip('Cerrar búsqueda'));
      expect(app.charges.lists, before + 1);
      await close(tester);
    });

    testWidgets('el historial con error ofrece reintentar', (tester) async {
      final app = TestApp(charges: FakeCharges(items: [charge()]));
      app.charges.getError = offline;
      await app.open(tester);
      app.container.read(routerProvider).go(Routes.activity);
      await settle(tester);
      expect(find.text('Reintentar'), findsWidgets);
      await close(tester);
    });
  });

  group('asistente', () {
    testWidgets('la conversación no pasa a otra cuenta', (tester) async {
      final app = TestApp();
      await app.open(tester);
      app.container.read(routerProvider).go(Routes.assistant);
      await settle(tester);
      await tester.enterText(find.byType(TextField), '¿Cuánto vendí?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(find.textContaining('Respuesta: ¿Cuánto vendí?'), findsOneWidget);

      app.auth.userId = 'u2';
      await app.container.read(sessionProvider.notifier).logout();
      await app.container
          .read(sessionProvider.notifier)
          .login('otra@tienda.mx', 'x');
      await settle(tester);
      app.container.read(routerProvider).go(Routes.assistant);
      await settle(tester);
      expect(find.textContaining('Respuesta: ¿Cuánto vendí?'), findsNothing);
      await close(tester);
    });
  });

  group('modelos', () {
    test('la conversación enviada respeta los límites del backend', () {
      final long = [
        for (var i = 0; i < 30; i++)
          AssistantMessage(
            role: i.isEven ? 'user' : 'assistant',
            text: 'a' * 3000,
          ),
      ];
      final sent = assistantHistory(long);
      expect(sent.length, lessThanOrEqualTo(20));
    });

    test('un cobro con motivo desconocido no queda en blanco', () {
      expect(
        charge(status: 'CANCELLED', reason: 'nuevo').reasonLabel,
        isNotEmpty,
      );
      expect(charge(status: 'RARO').status, ChargeStatus.failed);
    });

    test('los errores de red dicen qué hacer', () {
      expect(const ApiException.timeout().message, contains('espera'));
    });
  });

  group('tamaños de pantalla', () {
    const sizes = [Size(360, 640), Size(1280, 720)];
    for (final size in sizes) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('sin desbordes a ${size.width.toInt()} px, letra x$scale', (
          tester,
        ) async {
          for (final route in [
            Routes.welcome,
            Routes.login,
            Routes.register,
            Routes.forgot,
            Routes.privacy,
          ]) {
            await TestApp(auth: FakeAuth(signedIn: false))
                .open(tester, route: route, size: size, textScale: scale);
            expect(tester.takeException(), isNull, reason: route);
            await close(tester);
          }
          for (final route in [
            Routes.home,
            Routes.activity,
            Routes.assistant,
            Routes.newCharge,
            Routes.chargeQr('c1'),
            Routes.stats,
            Routes.goals,
            Routes.profile,
          ]) {
            final app = TestApp(
              charges: FakeCharges(
                current: charge(simulated: true, amount: 123456789),
                items: [charge(amount: 123456789)],
              ),
              insights: FakeInsights(todayCents: 123456789, pending: 2),
            );
            await app.open(tester, size: size, textScale: scale);
            app.container.read(routerProvider).go(route);
            await settle(tester);
            expect(tester.takeException(), isNull, reason: route);
            await close(tester);
          }
        });
      }
    }

    testWidgets('en pantalla ancha los botones no se estiran', (tester) async {
      await TestApp(auth: FakeAuth(signedIn: false))
          .open(tester, size: const Size(1280, 720));
      for (final b in find.byType(OutlinedButton).evaluate()) {
        expect(b.size!.width, lessThanOrEqualTo(AppFrame.maxWidth));
      }
      await close(tester);
    });

    testWidgets('el flujo de cobro cumple tamaño y etiquetas táctiles', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final route in [
        Routes.home,
        Routes.newCharge,
        Routes.chargeQr('c1'),
      ]) {
        final app = TestApp(
          charges: FakeCharges(current: charge(simulated: true)),
        );
        await app.open(tester, size: const Size(360, 760));
        unawaited(app.container.read(routerProvider).push(route));
        await settle(tester);
        await expectLater(
          tester,
          meetsGuideline(androidTapTargetGuideline),
          reason: route,
        );
        await expectLater(
          tester,
          meetsGuideline(labeledTapTargetGuideline),
          reason: route,
        );
        await close(tester);
      }
      handle.dispose();
    });
  });
}
