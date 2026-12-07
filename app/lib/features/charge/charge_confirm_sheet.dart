import 'dart:async';

import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Paso de confirmación antes de pedir el QR a Pey. Se usa desde el teclado
/// y desde las propuestas de SmartFlow: ningún cobro se genera sin este paso.
///
/// Devuelve `true` si el cobro se creó y la app ya navegó al QR.
Future<bool> confirmAndCreateCharge(
  BuildContext context,
  WidgetRef ref, {
  required int amountCents,
  required String concept,
  required String idempotencyKey,
  String? proposalId,
  bool replaceRoute = true,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ConfirmSheet(
      amountCents: amountCents,
      concept: concept,
      fromSmartFlow: proposalId != null,
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  try {
    final charge = await ref
        .read(chargesRepositoryProvider)
        .create(
          amountCents: amountCents,
          concept: concept,
          idempotencyKey: idempotencyKey,
          proposalId: proposalId,
        );
    refreshSalesData(ref);
    if (!context.mounted) return true;
    final route = Routes.chargeQr(charge.id);
    if (replaceRoute) {
      context.pushReplacement(route);
    } else {
      // Sin await: el flujo del QR puede terminar con context.go(home), que
      // no completa este push. El cobro ya existe en este punto.
      unawaited(context.push(route));
    }
    return true;
  } on Exception catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

class _ConfirmSheet extends ConsumerWidget {
  const new({
    required this.amountCents,
    required this.concept,
    required this.fromSmartFlow,
  });

  final int amountCents;
  final String concept;
  final bool fromSmartFlow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.finova;
    final config = ref.watch(serverConfigProvider).value;
    final isSimulation = config?.isSimulation ?? true;
    final minutes = ((config?.chargeExpirationSeconds ?? 0) / 60).round();
    final rows = <(String, String)>[
      ('Concepto', concept.isEmpty ? 'Cobro CoDi' : concept),
      (
        'Método',
        isSimulation ? 'SIMULACIÓN (sin dinero real)' : 'CoDi vía Pey',
      ),
      ('Vigencia del QR', minutes > 0 ? '$minutes minutos' : 'Sin vencimiento'),
      if (fromSmartFlow) ('Origen', 'Propuesta de FINOVA AI'),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Confirma el cobro', style: context.text.titleLarge),
            const SizedBox(height: Space.lg),
            Center(
              child: AmountText(
                amountCents,
                style: context.text.displayMedium,
                centsColor: c.muted,
              ),
            ),
            const SizedBox(height: Space.lg),
            FCard(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.lg,
                vertical: Space.sm,
              ),
              child: Column(
                children: [
                  for (final (label, value) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Row(
                        children: [
                          Text(
                            label,
                            style: context.text.bodyMedium?.copyWith(
                              color: c.muted,
                            ),
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Text(
                              value,
                              textAlign: TextAlign.end,
                              style: context.text.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.md),
            Text(
              'La venta se registra solo cuando el banco del cliente confirma '
              'el pago a FINOVA. Mostrar el QR no es un cobro realizado.',
              style: context.text.bodySmall?.copyWith(color: c.muted),
            ),
            const SizedBox(height: Space.lg),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: Text(
                isSimulation
                    ? 'Confirmar y generar QR (simulación)'
                    : 'Confirmar y generar QR CoDi',
              ),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Editar'),
            ),
          ],
        ),
      ),
    );
  }
}
