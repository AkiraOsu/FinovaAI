import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  test('Charge.fromJson lee el contrato del backend', () {
    final c = Charge.fromJson({
      'id': '99fc49f9-9958-407a-a65d-52305ff75b20',
      'amountCents': 125000,
      'concept': '',
      'status': 'SUCCEEDED',
      'statusReason': null,
      'provider': 'simulated',
      'isSimulated': true,
      'qrString': 'FINOVA-SIMULACION|NO-ES-UN-COBRO-REAL|SIM1|125000',
      'reference': '6552696',
      'providerQrId': 'SIM1',
      'expiresAt': '2026-12-07T22:01:00.000Z',
      'paidAt': '2026-12-07T21:51:00.000Z',
      'createdAt': '2026-12-07T21:50:00.000Z',
      'payments': [
        {
          'id': 'p1',
          'providerTransactionId': 'SIMTX1',
          'amountCents': 125000,
          'isSimulated': true,
          'flags': <String>[],
          'paidAt': '2026-12-07T21:51:00.000Z',
        },
      ],
    });
    expect(c.status, ChargeStatus.succeeded);
    expect(c.displayConcept, 'Cobro CoDi');
    expect(c.isSimulated, isTrue);
    expect(c.payments.single.amountCents, 125000);
  });

  test('estado desconocido se trata como fallido', () {
    expect(ChargeStatus.parse('RARO'), ChargeStatus.failed);
  });

  test('formatea pesos mexicanos desde centavos', () {
    expect(formatMxn(125050), r'$1,250.50');
    expect(formatMxn(0), r'$0.00');
  });

  test('concuerda singular y plural', () {
    expect(countLabel(1, 'cobro', 'cobros'), '1 cobro');
    expect(
      countLabel(3, 'pago simulado', 'pagos simulados', prefix: 'Incluye '),
      'Incluye 3 pagos simulados',
    );
    expect(countLabel(0, 'cobro', 'cobros', suffix: ' hoy'), '0 cobros hoy');
  });

  test('iniciales del negocio', () {
    expect(initials('Panadería La Espiga'), 'PL');
    expect(initials('  '), 'F');
  });
}
