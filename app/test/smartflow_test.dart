import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/features/insights/pulse_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(Widget child) => MaterialApp(
  theme: ThemeData(extensions: const [FinovaColors.light]),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

GoalProgress goal({int collected = 125000, int pending = 30000}) =>
    GoalProgress.fromJson({
      'period': 'week',
      'targetCents': 500000,
      'collectedCents': collected,
      'pendingCents': pending,
      'remainingCents': 500000 - collected,
      'progressPct': collected / 5000,
      'reached': collected >= 500000,
      'daysLeft': 3,
      'neededPerDayCents': 125000,
      'simulatedCount': 0,
      'recommendations': [
        r'Te faltan $3,750.00: $1,250.00 por día en los 3 días que quedan.',
      ],
    });

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  test('propuesta de cobro de SmartFlow', () {
    final p = Proposal.fromJson({
      'kind': 'charge',
      'id': '6f1c2c1e-9d7e-4c55-9a51-111111111111',
      'amountCents': 18500,
      'concept': '2 cafés y 1 sándwich',
      'items': [
        {'description': 'cafés', 'quantity': 2, 'unitPriceCents': 4500},
        {'description': 'sándwich', 'quantity': 1, 'unitPriceCents': 9500},
      ],
      'summary': r'Cobro de $185.00',
    });
    expect(p, isA<ChargeProposal>());
    final c = p as ChargeProposal;
    expect(c.amountCents, 18500);
    expect(c.items.first.quantity, 2);
  });

  test('propuesta de meta', () {
    final p = Proposal.fromJson({
      'kind': 'goal',
      'id': 'x',
      'period': 'month',
      'targetCents': 2000000,
      'summary': '',
    });
    expect(p, isA<GoalProposal>());
    expect((p as GoalProposal).period, GoalPeriod.month);
  });

  test('estado en palabras: Pey solo documenta PENDING y PAID', () {
    Charge charge(String status, [String? reason]) => Charge.fromJson({
      'id': 'a',
      'status': status,
      'statusReason': reason,
      'createdAt': '2026-12-07T10:00:00Z',
    });
    expect(charge('PENDING').statusLabel, 'Esperando pago');
    expect(charge('SUCCEEDED').statusLabel, 'Pago confirmado');
    expect(charge('CANCELLED', 'expired').statusLabel, 'Solicitud expirada');
    expect(charge('CANCELLED', 'cancelled_by_user').statusLabel, 'Cancelado');
  });

  test('el avance de la meta solo usa lo cobrado', () {
    expect(goal().fraction, 0.25);
    expect(goal(collected: 600000).fraction, 1);
  });

  testWidgets('la tarjeta de meta separa lo pendiente', (tester) async {
    await tester.pumpWidget(wrap(GoalProgressCard(goal: goal())));
    expect(find.text(r'$1,250.00 cobrados de $5,000.00'), findsOneWidget);
    expect(find.text(r'$300.00 pendientes (aún no cuentan)'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
  });

  testWidgets('Business Pulse muestra el resumen y los insights', (
    tester,
  ) async {
    final pulse = Pulse.fromJson({
      'headline': 'Hoy realizaste 3 transacciones.',
      'today': {'totalCents': 45000, 'count': 3},
      'insights': [
        {
          'id': 'best_weekday',
          'tone': 'positive',
          'title': 'Tu mejor día',
          'text': 'Tus ventas suelen aumentar los viernes.',
        },
      ],
      'needsMoreData': <String>[],
      'goals': <Object>[],
      'hasData': true,
    });
    await tester.pumpWidget(wrap(PulseCard(pulse: pulse)));
    expect(find.text('Hoy realizaste 3 transacciones.'), findsOneWidget);
    expect(
      find.text('Tus ventas suelen aumentar los viernes.'),
      findsOneWidget,
    );
  });
}
