/// Lógica del teclado de monto, separada de la UI para poder probarla.
///
/// El monto se maneja como texto ("1250.5") y se convierte a centavos al
/// final, evitando errores de punto flotante.
class AmountInput {
  const new([this.text = '']);

  final String text;

  /// Límite por cobro que también valida el backend ($100,000.00).
  static const maxCents = 10000000;

  int get cents {
    if (text.isEmpty || text == '.') return 0;
    final parts = text.split('.');
    final pesos = int.tryParse(parts[0].isEmpty ? '0' : parts[0]) ?? 0;
    final dec = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    return pesos * 100 + (int.tryParse(dec.substring(0, 2)) ?? 0);
  }

  bool get isValid => cents > 0 && cents <= maxCents;

  AmountInput press(String key) {
    if (key == '⌫') {
      return AmountInput(
        text.isEmpty ? '' : text.substring(0, text.length - 1),
      );
    }
    if (key == '.') {
      if (text.contains('.')) return this;
      return AmountInput(text.isEmpty ? '0.' : '$text.');
    }
    if (!RegExp(r'^\d$').hasMatch(key)) return this;
    final dot = text.indexOf('.');
    if (dot >= 0 && text.length - dot > 2) return this; // máx. 2 decimales
    if (text == '0') return AmountInput(key);
    final next = AmountInput('$text$key');
    return next.cents > maxCents ? this : next;
  }

  /// Suma un monto rápido (+$50, +$100...).
  AmountInput add(int addCents) {
    final total = cents + addCents;
    if (total > maxCents) return this;
    final pesos = total ~/ 100;
    final dec = total % 100;
    return AmountInput(
      dec == 0 ? '$pesos' : '$pesos.${'$dec'.padLeft(2, '0')}',
    );
  }
}
