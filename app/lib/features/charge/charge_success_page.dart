import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/receipt_card.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Paso 3 del cobro: pago confirmado por el backend y venta registrada.
class ChargeSuccessPage extends ConsumerWidget {
  const new({required this.chargeId, super.key, this.confirmed});

  final String chargeId;

  /// Cobro que el backend acaba de confirmar. Evita pedirlo otra vez: si la
  /// red falla justo después del pago, la confirmación ya se tiene.
  final Charge? confirmed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.finova;
    final async = confirmed != null
        ? AsyncData(confirmed!)
        : ref.watch(chargeDetailProvider(chargeId));
    final paid = async.value?.status == ChargeStatus.succeeded;
    return Scaffold(
      backgroundColor: paid ? c.positiveSoft : null,
      body: SafeArea(
        child: switch (async) {
          AsyncData(:final value) => _Success(charge: value),
          AsyncError(:final error) => Center(
            child: ErrorView(
              error: error,
              onRetry: () => ref.invalidate(chargeDetailProvider(chargeId)),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _Success extends StatelessWidget {
  const new({required this.charge});

  final Charge charge;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final paid = charge.status == ChargeStatus.succeeded;
    return ListView(
      padding: const EdgeInsets.all(Space.page),
      children: [
        const SizedBox(height: Space.xxl),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: Motion.base,
            curve: Curves.easeOutBack,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: paid ? c.positive : c.warning,
                borderRadius: BorderRadius.circular(Radii.card),
              ),
              child: Icon(
                paid ? Icons.check_rounded : Icons.info_outline_rounded,
                color: paid ? c.onPositive : FinovaPalette.ink,
                size: 40,
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        Text(
          paid
              ? (charge.isSimulated
                    ? 'Pago simulado recibido'
                    : 'Pago recibido')
              : charge.statusLabel,
          textAlign: TextAlign.center,
          style: context.text.titleMedium?.copyWith(
            color: paid ? c.positiveText : c.warningText,
          ),
        ),
        const SizedBox(height: Space.xs),
        Center(
          child: AmountText(
            // Lo que de verdad entró, aunque no sea igual al monto del cobro.
            paid && charge.receivedCents > 0
                ? charge.receivedCents
                : charge.amountCents,
            style: context.text.displayMedium,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          switch ((paid, charge.isSimulated)) {
            (false, _) =>
              charge.reasonLabel ?? 'El pago de este cobro no está confirmado.',
            (_, true) =>
              'Venta registrada como SIMULACIÓN. No entró dinero real.',
            (_, false) => 'Venta registrada en tu historial.',
          },
          textAlign: TextAlign.center,
          style: context.text.bodySmall,
        ),
        if (paid && charge.statusReason == 'paid_after_cancel') ...[
          const SizedBox(height: Space.lg),
          const NoticeBox(
            'Este pago llegó después de que el cobro se canceló o venció. El '
            'dinero sí entró. Si ya le cobraste otra vez a tu cliente, '
            'devuélvele uno de los dos pagos.',
          ),
        ] else if (charge.surplusCents > 0) ...[
          const SizedBox(height: Space.lg),
          NoticeBox(
            'Recibiste ${formatMxn(charge.surplusCents)} más que el cobro de '
            '${formatMxn(charge.amountCents)}. Revisa con tu cliente si debes '
            'devolverle la diferencia.',
          ),
        ],
        const SizedBox(height: Space.xxl),
        ReceiptCard(charge: charge),
        const SizedBox(height: Space.xxl),
        FilledButton(
          onPressed: () => context.pushReplacement(Routes.newCharge),
          child: const Text('Nuevo cobro'),
        ),
        const SizedBox(height: Space.md),
        OutlinedButton(
          onPressed: () => context.go(Routes.home),
          child: const Text('Ir al inicio'),
        ),
      ],
    );
  }
}
