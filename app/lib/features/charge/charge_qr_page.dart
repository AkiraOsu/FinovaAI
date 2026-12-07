import 'dart:async';

import 'package:finova_ai/core/config/app_config.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Paso 2 del cobro: muestra el QR CoDi y espera la confirmación del pago.
///
/// La app consulta el estado cada 2 s. El backend es quien confirma el pago
/// (webhook firmado de Pey o conciliación con su API); la app nunca marca un
/// cobro como pagado por su cuenta.
class ChargeQrPage extends ConsumerStatefulWidget {
  const new({required this.chargeId, super.key});

  final String chargeId;

  @override
  ConsumerState<ChargeQrPage> createState() => _ChargeQrPageState();
}

class _ChargeQrPageState extends ConsumerState<ChargeQrPage> {
  Charge? _charge;
  Object? _error;
  Timer? _poll;
  Timer? _clock;
  bool _busy = false;
  bool _fetching = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
    _poll = Timer.periodic(AppConfig.chargePollInterval, (_) => _fetch());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final charge = await ref
          .read(chargesRepositoryProvider)
          .get(widget.chargeId);
      if (!mounted) return;
      setState(() {
        _charge = charge;
        _error = null;
      });
      _onStatus(charge);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _fetching = false;
    }
  }

  void _onStatus(Charge charge) {
    if (charge.isPending) return;
    _poll?.cancel();
    _clock?.cancel();
    refreshSalesData(ref);
    if (charge.status == ChargeStatus.succeeded) {
      unawaited(HapticFeedback.mediumImpact());
      context.pushReplacement(Routes.chargeSuccess(charge.id));
    }
  }

  Future<void> _cancel() async {
    final charge = _charge;
    if (charge == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cancelar este cobro?'),
        content: Text(
          charge.isSimulated
              ? 'El cobro quedará como cancelado.'
              : 'El cobro quedará como cancelado en FINOVA. Pey no permite '
                    'anular el QR: si el cliente paga antes de que venza, el '
                    'pago se registrará y lo verás marcado en el historial.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Volver'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancelar cobro'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => ref.read(chargesRepositoryProvider).cancel(charge.id));
  }

  Future<void> _simulate() => _run(
    () => ref.read(chargesRepositoryProvider).simulatePayment(widget.chargeId),
  );

  Future<void> _run(Future<Charge> Function() action) async {
    setState(() => _busy = true);
    try {
      final charge = await action();
      if (!mounted) return;
      setState(() => _charge = charge);
      _onStatus(charge);
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final charge = _charge;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          charge?.isSimulated ?? false ? 'Cobro simulado' : 'Cobro CoDi',
        ),
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Icons.close_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(Routes.home),
        ),
      ),
      body: SafeArea(
        top: false,
        child: charge == null
            ? Center(
                child: _error != null
                    ? ErrorView(error: _error!, onRetry: _fetch)
                    : const CircularProgressIndicator(),
              )
            : _Content(
                charge: charge,
                busy: _busy,
                offline: _error != null,
                onCancel: _cancel,
                onSimulate: _simulate,
              ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const new({
    required this.charge,
    required this.busy,
    required this.offline,
    required this.onCancel,
    required this.onSimulate,
  });

  final Charge charge;
  final bool busy;
  final bool offline;
  final VoidCallback onCancel;
  final VoidCallback onSimulate;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final remaining = charge.expiresAt?.difference(DateTime.now());
    final pending = charge.isPending;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      children: [
        if (charge.isSimulated) ...[
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(Radii.md)),
            child: SimulationBanner(),
          ),
          const SizedBox(height: Space.md),
        ],
        FCard(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            children: [
              _StatusPill(charge: charge, remaining: remaining),
              const SizedBox(height: Space.md),
              AmountText(charge.amountCents, style: context.text.displaySmall),
              const SizedBox(height: Space.xs),
              Text(charge.displayConcept, style: context.text.bodySmall),
              const SizedBox(height: Space.xl),
              AnimatedOpacity(
                duration: Motion.base,
                opacity: pending ? 1 : 0.25,
                child: _QrBox(charge: charge),
              ),
              const SizedBox(height: Space.md),
              Text(
                'Referencia ${charge.reference}',
                style: context.text.labelSmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        if (pending)
          FCard(
            child: Column(
              children: [
                for (final (i, step)
                    in (charge.isSimulated
                            ? const [
                                'QR de prueba: ningún banco puede pagarlo',
                                'Toca “Simular pago del cliente”',
                                'FINOVA confirma y registra la venta simulada',
                              ]
                            : const [
                                'Tu cliente abre la app de su banco',
                                'Escanea el código CoDi y confirma el pago',
                                'FINOVA confirma y registra la venta',
                              ])
                        .indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.cardAlt,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: context.text.labelSmall,
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Text(step, style: context.text.bodyMedium),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        else
          FCard(
            color: c.cardAlt,
            child: Text(
              charge.reasonLabel ?? 'Este cobro ya no está pendiente.',
              style: context.text.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
        if (offline) ...[
          const SizedBox(height: Space.sm),
          Text(
            'Sin conexión. Seguimos intentando…',
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: c.warning),
          ),
        ],
        const SizedBox(height: Space.lg),
        if (pending && charge.isSimulated) ...[
          FilledButton.icon(
            onPressed: busy ? null : onSimulate,
            style: FilledButton.styleFrom(
              backgroundColor: c.positive,
              foregroundColor: c.onPositive,
            ),
            icon: const Icon(Icons.science_outlined),
            label: const Text('Simular pago del cliente'),
          ),
          const SizedBox(height: Space.md),
        ],
        if (pending) ...[
          if (!charge.isSimulated) ...[
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: charge.qrString));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Código CoDi copiado')),
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copiar código CoDi'),
            ),
            const SizedBox(height: Space.md),
          ],
          TextButton(
            onPressed: busy ? null : onCancel,
            child: const Text('Cancelar cobro'),
          ),
        ] else
          FilledButton(
            onPressed: () => context.pushReplacement(Routes.newCharge),
            child: const Text('Nuevo cobro'),
          ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const new({required this.charge, required this.remaining});

  final Charge charge;
  final Duration? remaining;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    if (!charge.isPending) {
      return StatusChip(charge.status, reason: charge.statusReason);
    }
    final r = remaining;
    final time = r == null || r.isNegative
        ? ''
        : ' · ${r.inMinutes}:${(r.inSeconds % 60).toString().padLeft(2, '0')}';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: c.warningSoft,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: c.warning,
              ),
            ),
            const SizedBox(width: Space.sm),
            Text(
              'Esperando pago$time',
              style: context.text.labelSmall?.copyWith(
                color: c.warning,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QrBox extends StatelessWidget {
  const new({required this.charge});

  final Charge charge;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final qr = Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        // Fondo blanco siempre: los lectores de QR necesitan contraste.
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.line),
      ),
      child: QrImageView(
        data: charge.qrString,
        size: 220,
        backgroundColor: Colors.white,
        semanticsLabel: charge.isSimulated
            ? 'Código QR de simulación, no se puede pagar'
            : 'Código QR CoDi para pagar',
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: FinovaPalette.ink,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: FinovaPalette.ink,
        ),
      ),
    );
    if (!charge.isSimulated) return qr;
    return Stack(
      alignment: Alignment.center,
      children: [
        qr,
        Transform.rotate(
          angle: -0.35,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: c.warning,
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            child: Text(
              'SIMULACIÓN',
              style: context.text.titleSmall?.copyWith(
                color: Colors.white,
                letterSpacing: 2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
