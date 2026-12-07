import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? ThemeData(extensions: const [FinovaColors.light]),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  // Los temas usan ThemeData básico: las pruebas no descargan fuentes.

  testWidgets('la franja de simulación avisa que no hay dinero real', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const SimulationBanner()));
    expect(
      find.text('SIMULACIÓN · Los cobros no mueven dinero real'),
      findsOneWidget,
    );
  });

  testWidgets('StatusChip muestra el estado en español', (tester) async {
    await tester.pumpWidget(
      wrap(
        const Column(
          children: [
            StatusChip(ChargeStatus.pending),
            StatusChip(ChargeStatus.succeeded),
            StatusChip(ChargeStatus.failed),
            StatusChip(ChargeStatus.cancelled),
            StatusChip(ChargeStatus.cancelled, reason: 'expired'),
          ],
        ),
      ),
    );
    for (final label in [
      'Esperando pago',
      'Pagado',
      'Fallido',
      'Cancelado',
      'Expirado',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('el tema oscuro se construye sin errores', (tester) async {
    await tester.pumpWidget(
      wrap(
        const FinovaLogo(),
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [FinovaColors.dark],
        ),
      ),
    );
    expect(find.text('FINOVA AI'), findsOneWidget);
  });
}
