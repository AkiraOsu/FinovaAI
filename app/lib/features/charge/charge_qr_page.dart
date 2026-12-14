import 'dart:async';
import 'dart:math' as math;

import 'package:finova_ai/core/config/app_config.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/utils/formatters.dart';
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

class _ChargeQrPageState extends ConsumerState<ChargeQrPage>
    with WidgetsBindingObserver {
  Charge? _charge;
  Object? _error;
  Timer? _poll;
  bool _busy = false;
  bool _fetching = false;

  /// Ya se navegó a la pantalla de éxito: se ignora cualquier respuesta.
  bool _done = false;

  /// Número de la última solicitud. Una respuesta vieja (por ejemplo, un
  /// "pendiente" que salió antes de cancelar) no debe pisar a una nueva.
  int _request = 0;

  /// Ciclos de consulta desde la última respuesta del backend.
  int _silentTicks = 0;
  int _slowTicks = 0;

  /// Con 6 ciclos de 2 s sin respuesta se avisa que no hay conexión.
  static const _silentLimit = 6;

  bool get _offline => _error != null || _silentTicks >= _silentLimit;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_fetch());
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_done || _poll != null || !_shouldWatch) return;
        // La solicitud que quedó abierta antes de dormir puede no terminar.
        unawaited(_fetch(force: true));
        _startPolling();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _stopPolling();
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(AppConfig.chargePollInterval, (_) => _tick());
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  void _tick() {
    if (_busy) return;
    // Un cobro cerrado que todavía puede recibir dinero se consulta cada 10 s.
    if (!(_charge?.isPending ?? true) && ++_slowTicks % 5 != 0) return;
    _silentTicks++;
    if (_silentTicks == _silentLimit) setState(() {});
    unawaited(_fetch());
  }

  /// Se sigue consultando un cobro pendiente. También uno real cancelado o
  /// vencido hasta 2 minutos después de que el QR deja de servir: Pey no
  /// anula el QR y el cliente todavía puede pagarlo.
  bool get _shouldWatch {
    final charge = _charge;
    if (charge == null || charge.isPending) return true;
    if (charge.isSimulated || charge.status != ChargeStatus.cancelled) {
      return false;
    }
    if (charge.isUnverified) return true;
    final end = charge.expiresAt;
    return end != null &&
        DateTime.now().isBefore(end.add(const Duration(minutes: 2)));
  }

  Future<void> _fetch({bool force = false}) async {
    if (_done || (_fetching && !force)) return;
    final id = ++_request;
    _fetching = true;
    try {
      final charge = await ref
          .read(chargesRepositoryProvider)
          .get(widget.chargeId, polling: _charge != null);
      if (mounted && id == _request) _apply(charge);
    } on Exception catch (e) {
      if (!mounted || id != _request) return;
      setState(() => _error = e);
      if (e is ApiException && e.statusCode == 404) _stopPolling();
    } finally {
      if (id == _request) _fetching = false;
    }
  }

  void _apply(Charge charge) {
    if (_done) return;
    final before = _charge;
    _silentTicks = 0;
    setState(() {
      _charge = charge;
      _error = null;
    });
    final changed =
        before?.status != charge.status ||
        before?.receivedCents != charge.receivedCents;
    if (changed && (before != null || !charge.isPending)) ref.refreshSales();
    if (charge.status == ChargeStatus.succeeded) {
      _done = true;
      _stopPolling();
      unawaited(HapticFeedback.mediumImpact());
      context.pushReplacement(Routes.chargeSuccess(charge.id), extra: charge);
    } else if (!_shouldWatch) {
      _stopPolling();
    }
  }

  Future<void> _cancel() async {
    final charge = _charge;
    if (charge == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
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
    if (ok != true || !mounted || _done) return;
    await _run(() => ref.read(chargesRepositoryProvider).cancel(charge.id));
  }

  Future<void> _simulate() => _run(
    () => ref.read(chargesRepositoryProvider).simulatePayment(widget.chargeId),
  );

  Future<void> _run(Future<Charge> Function() action) async {
    if (_busy) return;
    // Descarta la consulta que esté en vuelo: salió antes de esta acción.
    _request++;
    _fetching = false;
    setState(() => _busy = true);
    try {
      final charge = await action();
      if (mounted) _apply(charge);
    } on Exception catch (e) {
      if (!mounted) return;
      showError(context, e);
      // El estado pudo cambiar (por ejemplo, el cliente pagó justo antes).
      unawaited(_fetch(force: true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final charge = _charge;
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (charge?.isSimulated) {
          true => 'Cobro simulado',
          false => 'Cobro CoDi',
          null => 'Cobro',
        }),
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
                    ? SingleChildScrollView(
                        child: ErrorView(
                          error: _error!,
                          onRetry: () {
                            setState(() => _error = null);
                            unawaited(_fetch(force: true));
                            _startPolling();
                          },
                        ),
                      )
                    : const CircularProgressIndicator(
                        semanticsLabel: 'Cargando el cobro',
                      ),
              )
            : _Content(
                charge: charge,
                busy: _busy,
                offline: _offline && _shouldWatch,
                watching: _shouldWatch,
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
    required this.watching,
    required this.onCancel,
    required this.onSimulate,
  });

  final Charge charge;
  final bool busy;
  final bool offline;
  final bool watching;
  final VoidCallback onCancel;
  final VoidCallback onSimulate;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final pending = charge.isPending;
    final next = pending
        ? 'La venta se registra completa cuando llegue el resto.'
        : 'Este QR ya no sirve: cobra lo que falta con un cobro nuevo.';
    final content = ListView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      children: [
        if (charge.isSimulated) ...[
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(Radii.md)),
            child: SimulationBanner(),
          ),
          const SizedBox(height: Space.md),
        ],
        if (charge.isPartial) ...[
          NoticeBox(
            charge.receivedCents > 0
                ? 'Tu cliente pagó ${formatMxn(charge.receivedCents)} de '
                      '${formatMxn(charge.amountCents)}. Faltan '
                      '${formatMxn(charge.missingCents)}. $next'
                : 'Llegó un pago menor al monto. $next',
          ),
          const SizedBox(height: Space.md),
        ],
        FCard(
          child: Column(
            children: [
              _StatusPill(charge: charge),
              const SizedBox(height: Space.md),
              AmountText(charge.amountCents, style: context.text.displaySmall),
              const SizedBox(height: Space.xs),
              Text(
                charge.displayConcept,
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Space.lg),
              AnimatedOpacity(
                duration: Motion.base,
                opacity: pending ? 1 : 0.12,
                child: ExcludeSemantics(
                  excluding: !pending,
                  child: ChargeQr(charge: charge),
                ),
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
          _Steps(simulated: charge.isSimulated)
        else if (!charge.isPartial)
          FCard(
            color: c.cardAlt,
            child: Text(
              '${charge.reasonLabel ?? 'Este cobro ya no está pendiente.'}'
              '${watching ? _latePaymentNote : ''}',
              style: context.text.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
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
        if (!pending) ...[
          FilledButton(
            onPressed: () => context.pushReplacement(Routes.newCharge),
            child: const Text('Nuevo cobro'),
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
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Cancelar cobro'),
          ),
        ],
      ],
    );
    return Column(
      children: [
        // Fijo arriba: dentro de la lista no se vería con la pantalla
        // desplazada.
        if (offline)
          const Padding(
            padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: NoticeBox(
              'Se perdió la conexión con FINOVA. Seguimos intentando. No '
              'entregues la venta hasta ver “Pago recibido”.',
              icon: Icons.wifi_off_rounded,
              danger: true,
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}

const _latePaymentNote =
    '\n\nSi tu cliente ya pagó, revisa tu banco antes de cobrarle otra vez. '
    'Si el pago llega, lo verás aquí y en tu historial.';

class _Steps extends StatelessWidget {
  const new({required this.simulated});

  final bool simulated;

  @override
  Widget build(BuildContext context) {
    final steps = simulated
        ? const [
            'QR de prueba: ningún banco puede pagarlo',
            'Toca “Simular pago del cliente”',
            'FINOVA confirma y registra la venta simulada',
          ]
        : const [
            'Tu cliente abre la app de su banco',
            'Escanea el código CoDi y confirma el pago',
            'FINOVA confirma y registra la venta',
          ];
    return FCard(
      child: Column(
        children: [
          for (final (i, step) in steps.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: context.finova.cardAlt,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${i + 1}', style: context.text.labelSmall),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(child: Text(step, style: context.text.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Estado del cobro con cuenta regresiva. Tiene su propio reloj para no
/// redibujar el QR cada segundo.
class _StatusPill extends StatefulWidget {
  const new({required this.charge});

  final Charge charge;

  @override
  State<_StatusPill> createState() => _StatusPillState();
}

class _StatusPillState extends State<_StatusPill> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.charge.isPending) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final charge = widget.charge;
    if (!charge.isPending || charge.isPartial) {
      return Semantics(
        liveRegion: true,
        child: StatusChip(
          charge.status,
          reason: charge.isPartial ? 'partial_payment' : charge.statusReason,
        ),
      );
    }
    final r = charge.expiresAt?.difference(DateTime.now());
    final (text, label) = switch (r) {
      null => ('Esperando pago', 'Esperando pago'),
      Duration(isNegative: true) => ('Revisando el pago', 'Revisando el pago'),
      _ => (
        'Esperando pago · ${r.inMinutes}:'
            '${(r.inSeconds % 60).toString().padLeft(2, '0')}',
        // Sin segundos: el lector de pantalla leería el cambio cada segundo.
        'Esperando pago. El QR vence en ${r.inMinutes + 1} min',
      ),
    };
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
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
                color: c.warningText,
              ),
            ),
            const SizedBox(width: Space.sm),
            Flexible(
              child: Text(
                text,
                style: context.text.labelMedium?.copyWith(
                  color: c.warningText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// QR del cobro. Siempre oscuro sobre blanco, también en tema oscuro, y con
/// margen blanco de 4 módulos o más: los lectores lo necesitan. Codifica el
/// `qrString` del backend sin cambiarlo.
class ChargeQr extends StatelessWidget {
  const new({required this.charge, super.key});

  final Charge charge;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math.min(constraints.maxWidth, 340).toDouble();
        final qr = Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: c.line),
          ),
          child: charge.qrString.isEmpty
              ? const _QrError()
              : QrImageView(
                  data: charge.qrString,
                  padding: EdgeInsets.all(size * 0.11),
                  semanticsLabel: charge.isSimulated
                      ? 'Código QR de simulación, no se puede pagar'
                      : 'Código QR CoDi para pagar',
                  errorStateBuilder: (_, _) => const _QrError(),
                ),
        );
        if (!charge.isSimulated) return Center(child: qr);
        return Stack(
          alignment: Alignment.center,
          children: [
            qr,
            ExcludeSemantics(
              child: Transform.rotate(
                angle: -0.35,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: FinovaPalette.amber,
                    borderRadius: BorderRadius.circular(Radii.sm),
                  ),
                  child: Text(
                    'SIMULACIÓN',
                    textScaler: TextScaler.noScaling,
                    style: context.text.titleSmall?.copyWith(
                      color: FinovaPalette.ink,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QrError extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Text(
        'No se pudo mostrar el QR. Cancela este cobro y haz uno nuevo.',
        textAlign: TextAlign.center,
        style: context.text.bodyMedium?.copyWith(color: FinovaPalette.ink),
      ),
    ),
  );
}
