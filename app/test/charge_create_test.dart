import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/features/charge/charge_attempt.dart';
import 'package:finova_ai/features/charge/charge_qr_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  setUpAll(setUpFonts);

  Future<TestApp> openAmount(WidgetTester tester, {FakeAuth? auth}) async {
    final app = TestApp(
      charges: FakeCharges(current: charge()),
      auth: auth ?? FakeAuth(simulation: false),
    );
    await app.open(tester, route: Routes.newCharge);
    return app;
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  final confirm = find.textContaining('Confirmar y generar QR');

  test('la llave cambia solo si cambia el monto o el concepto', () {
    final a = ChargeAttempt();
    final key = a.keyFor(100, 'Café');
    expect(a.keyFor(100, 'Café'), key);
    expect(a.keyFor(200, 'Café'), isNot(key));
    expect(a.keyFor(200, 'Pan'), isNot(a.keyFor(200, 'Café')));
  });

  testWidgets('reintentar usa la misma llave y no duplica el cobro', (
    tester,
  ) async {
    final app = await openAmount(tester);
    app.charges.createError = offline;
    await tap(tester, find.text('5'));
    await tap(tester, find.text('Continuar'));
    await tap(tester, confirm);
    expect(find.text('No se generó el QR'), findsOneWidget);

    app.charges.createError = null;
    await tap(tester, find.text('Reintentar'));
    expect(find.byType(ChargeQrPage), findsOneWidget);
    expect(app.charges.creates, hasLength(2));
    expect(app.charges.creates.map((c) => c.key).toSet(), hasLength(1));
    await close(tester);
  });

  testWidgets('cerrar el error y volver a confirmar conserva la llave; '
      'sumar con un atajo la cambia', (tester) async {
    final app = await openAmount(tester);
    app.charges.createError = offline;
    await tap(tester, find.text('5'));
    for (var i = 0; i < 2; i++) {
      await tap(tester, find.text('Continuar'));
      await tap(tester, confirm);
      await tap(tester, find.text('Cerrar'));
    }
    await tap(tester, find.text(r'+ $50'));
    await tap(tester, find.text('Continuar'));
    await tap(tester, confirm);
    await tap(tester, find.text('Cerrar'));

    final [a, b, c] = app.charges.creates;
    expect(a.key, b.key);
    expect(c.amount, isNot(a.amount));
    expect(c.key, isNot(a.key));
    await close(tester);
  });

  testWidgets('sin permiso para cobros reales: mensaje claro, sin reintentar', (
    tester,
  ) async {
    const text =
        'Tu negocio todavía no está habilitado para cobros reales en FINOVA';
    final app = await openAmount(tester);
    app.charges.createError = const ApiException(
      statusCode: 403,
      code: 'REAL_CHARGES_NOT_ENABLED',
      message: text,
    );
    await tap(tester, find.text('5'));
    await tap(tester, find.text('Continuar'));
    await tap(tester, confirm);
    expect(find.text(text), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
    expect(find.text('Cerrar'), findsOneWidget);
    await close(tester);
  });

  testWidgets('la confirmación dice si el cobro es simulado o real según el '
      'servidor en ese momento', (tester) async {
    final auth = FakeAuth();
    await openAmount(tester, auth: auth);
    // El servidor cambió a cobros reales con la app abierta.
    auth.simulation = false;
    await tap(tester, find.text('5'));
    await tap(tester, find.text('Continuar'));
    expect(find.text('Confirmar y generar QR CoDi'), findsOneWidget);
    expect(find.textContaining('SIMULACIÓN (sin'), findsNothing);
    await close(tester);
  });

  testWidgets('sin saber el modo no se puede confirmar', (tester) async {
    final auth = FakeAuth();
    final app = await openAmount(tester, auth: auth);
    auth.configError = offline;
    await tap(tester, find.text('5'));
    await tap(tester, find.text('Continuar'));
    await tap(tester, confirm);
    expect(app.charges.creates, isEmpty);
    expect(find.text('Reintentar'), findsOneWidget);

    auth.configError = null;
    await tap(tester, find.text('Reintentar'));
    await tap(tester, confirm);
    expect(app.charges.creates, hasLength(1));
    await close(tester);
  });

  testWidgets('el monto se puede escribir con el teclado físico', (
    tester,
  ) async {
    await openAmount(tester);
    for (final (key, ch) in [
      (LogicalKeyboardKey.digit4, '4'),
      (LogicalKeyboardKey.digit2, '2'),
      (LogicalKeyboardKey.period, '.'),
      (LogicalKeyboardKey.digit5, '5'),
    ]) {
      await tester.sendKeyDownEvent(key, character: ch);
      await tester.sendKeyUpEvent(key);
    }
    await settle(tester);
    expect(find.bySemanticsLabel(r'Monto $42.50'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(tester);
    expect(find.bySemanticsLabel(r'Monto $42.00'), findsOneWidget);
    await close(tester);
  });
}
