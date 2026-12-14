import 'package:finova_ai/design/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double ratio(Color fg, Color bg) {
  final a = fg.computeLuminance() + 0.05;
  final b = bg.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

void main() {
  for (final (name, c) in [
    ('claro', FinovaColors.light),
    ('oscuro', FinovaColors.dark),
  ]) {
    test('los textos del tema $name tienen contraste de 4.5 o más', () {
      final pairs = {
        'texto/tarjeta': (c.text, c.card),
        'atenuado/tarjeta': (c.muted, c.card),
        'atenuado/fondo': (c.muted, c.canvas),
        'atenuado/tarjeta alterna': (c.muted, c.cardAlt),
        'positivo/suave': (c.positiveText, c.positiveSoft),
        'positivo/tarjeta': (c.positiveText, c.card),
        'aviso/suave': (c.warningText, c.warningSoft),
        'aviso/tarjeta': (c.warningText, c.card),
        'peligro/suave': (c.dangerText, c.dangerSoft),
        'peligro/tarjeta': (c.dangerText, c.card),
        'botón positivo': (c.onPositive, c.positive),
        'franja oscura': (c.onHero, c.hero),
      };
      for (final MapEntry(:key, :value) in pairs.entries) {
        expect(
          ratio(value.$1, value.$2),
          greaterThanOrEqualTo(4.5),
          reason: key,
        );
      }
    });
  }
}
