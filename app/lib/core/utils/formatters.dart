import 'package:intl/intl.dart';

final _mxn = NumberFormat.currency(locale: 'es_MX', symbol: r'$');
final _mxnShort = NumberFormat.compactCurrency(
  locale: 'es_MX',
  symbol: r'$',
  decimalDigits: 1,
);

/// Formatea centavos como pesos mexicanos: 125050 → "$1,250.50".
String formatMxn(int cents) => _mxn.format(cents / 100);

/// Formato corto para ejes de gráficas: 1250000 → "$12.5 mil".
String formatMxnShort(int cents) => _mxnShort.format(cents / 100);

/// "24 nov 2026 · 14:32" en la hora local del teléfono.
String formatDateTime(DateTime d) =>
    '${DateFormat('d MMM y', 'es_MX').format(d.toLocal())} · '
    '${DateFormat('HH:mm').format(d.toLocal())}';

String formatTime(DateTime d) => DateFormat('HH:mm').format(d.toLocal());

String formatDay(DateTime d) =>
    DateFormat("EEEE d 'de' MMMM", 'es_MX').format(d.toLocal());

/// Iniciales para avatares: "Panadería La Espiga" → "PL".
String initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'F';
  final first = parts.first.characters.first;
  final second = parts.length > 1 ? parts[1].characters.first : '';
  return (first + second).toUpperCase();
}

extension on String {
  Iterable<String> get characters => runes.map(String.fromCharCode);
}

/// Saludo según la hora del día.
String greeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h < 12) return 'Buenos días';
  if (h < 19) return 'Buenas tardes';
  return 'Buenas noches';
}

/// "1 cobro", "3 cobros": cuenta con sustantivo en singular o plural.
/// `prefix` y `suffix` se pegan tal cual: "Incluye 2 cobros simulados".
String countLabel(
  int count,
  String one,
  String many, {
  String prefix = '',
  String suffix = '',
}) => '$prefix$count ${count == 1 ? one : many}$suffix';
