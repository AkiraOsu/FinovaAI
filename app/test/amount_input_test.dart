import 'package:finova_ai/features/charge/amount_input.dart';
import 'package:flutter_test/flutter_test.dart';

AmountInput type(String keys) =>
    keys.split('').fold(const AmountInput(), (a, k) => a.press(k));

void main() {
  group('AmountInput', () {
    test('convierte el texto a centavos sin errores de redondeo', () {
      expect(type('1250').cents, 125000);
      expect(type('1250.5').cents, 125050);
      expect(type('0.1').cents, 10);
      expect(type('19.99').cents, 1999);
    });

    test('acepta máximo dos decimales y un solo punto', () {
      expect(type('10.999').text, '10.99');
      expect(type('1..5').text, '1.5');
      expect(type('.5').text, '0.5');
    });

    test('borra con ⌫ y reemplaza el cero inicial', () {
      expect(type('125⌫').text, '12');
      expect(type('05').text, '5');
      expect(const AmountInput().press('⌫').text, '');
    });

    test('no permite montos mayores al límite ni cero', () {
      expect(type('1000000').cents, lessThanOrEqualTo(AmountInput.maxCents));
      expect(type('0').isValid, isFalse);
      expect(type('100000').isValid, isTrue);
    });

    test('suma montos rápidos', () {
      expect(type('12.5').add(5000).text, '62.50');
      expect(const AmountInput().add(10000).cents, 10000);
    });
  });
}
