import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/receipt_card.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Detalle de una transacción del historial.
class ChargeDetailPage extends ConsumerWidget {
  const new({required this.chargeId, super.key});

  final String chargeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(chargeDetailProvider(chargeId));
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle del cobro')),
      body: switch (async) {
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () => ref.refresh(chargeDetailProvider(chargeId).future),
          child: ListView(
            padding: const EdgeInsets.all(Space.page),
            children: [
              if (value.isSimulated) ...[
                const ClipRRect(
                  borderRadius: BorderRadius.all(Radius.circular(Radii.md)),
                  child: SimulationBanner(),
                ),
                const SizedBox(height: Space.lg),
              ],
              Center(
                child: StatusChip(value.status, reason: value.statusReason),
              ),
              const SizedBox(height: Space.sm),
              Center(
                child: AmountText(
                  value.amountCents,
                  style: context.text.displaySmall,
                ),
              ),
              const SizedBox(height: Space.xxl),
              ReceiptCard(charge: value),
              if (value.isPending) ...[
                const SizedBox(height: Space.xxl),
                FilledButton.icon(
                  onPressed: () => context.push(Routes.chargeQr(value.id)),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: const Text('Mostrar QR'),
                ),
              ],
            ],
          ),
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(chargeDetailProvider(chargeId)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
