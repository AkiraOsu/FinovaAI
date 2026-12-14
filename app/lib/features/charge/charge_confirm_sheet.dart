import 'dart:async';

import 'package:finova_ai/core/network/api_exception.dart';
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
  BuildContext context, {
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

  // La pantalla puede cerrarse mientras el servidor responde: después del
  // await no se usa `ref`, que deja de ser válido.
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = container.read(chargesRepositoryProvider);
  while (true) {
    try {
      final charge = await repo.create(
        amountCents: amountCents,
        concept: concept,
        idempotencyKey: idempotencyKey,
        proposalId: proposalId,
      );
      refreshSalesData(container);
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
      if (!context.mounted) return false;
      // Reintentar usa la misma llave: si el primer intento sí llegó, el
      // backend devuelve ese cobro y no crea otro.
      final retry = await showDialog<bool>(
        context: context,
        builder: (_) => _CreateErrorDialog(error: e),
      );
      if (retry != true || !context.mounted) return false;
    }
  }
}

/// Qué pasó al crear el cobro y qué hacer. Es un diálogo porque el mensaje no
/// debe desaparecer solo con un cliente enfrente.
class _CreateErrorDialog extends StatelessWidget {
  const new({required this.error});

  final Exception error;

  @override
  Widget build(BuildContext context) {
    final e = error;
    final canRetry = e is! ApiException || e.isTransient;
    final lost = e is ApiException && e.isConnection;
    return AlertDialog(
      scrollable: true,
      icon: Icon(Icons.error_outline_rounded, color: context.finova.dangerText),
      title: const Text('No se generó el QR'),
      content: Text(
        '${errorMessage(e)}'
        '${lost ? '\n\nPuedes reintentar: no se duplica el cobro.' : ''}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cerrar'),
        ),
        if (canRetry)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reintentar'),
          ),
      ],
    );
  }
}

class _ConfirmSheet extends ConsumerStatefulWidget {
  const new({
    required this.amountCents,
    required this.concept,
    required this.fromSmartFlow,
  });

  final int amountCents;
  final String concept;
  final bool fromSmartFlow;

  @override
  ConsumerState<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<_ConfirmSheet> {
  @override
  void initState() {
    super.initState();
    // El servidor pudo pasar de simulación a cobros reales con la app
    // abierta. Aquí se decide si hay dinero de por medio: se pregunta ahora.
    unawaited(
      Future.microtask(() {
        if (!mounted) return;
        ref.invalidate(serverConfigProvider);
        setState(() => _asked = true);
      }),
    );
  }

  /// Antes de preguntar, el dato guardado puede ser viejo.
  bool _asked = false;

  @override
  Widget build(BuildContext context) {
    final amountCents = widget.amountCents;
    final concept = widget.concept;
    final c = context.finova;
    final async = ref.watch(serverConfigProvider);
    final fresh = _asked && !async.isLoading && !async.hasError;
    final config = fresh ? async.value : null;
    final isSimulation = config?.isSimulation;
    final failed = _asked && !async.isLoading && async.hasError;
    final minutes = ((config?.chargeExpirationSeconds ?? 0) / 60).round();
    final rows = <(String, String)>[
      ('Concepto', concept.isEmpty ? 'Cobro CoDi' : concept),
      (
        'Método',
        switch (isSimulation) {
          true => 'SIMULACIÓN (sin dinero real)',
          false => 'CoDi vía Pey',
          null => failed ? 'Sin respuesta' : 'Consultando…',
        },
      ),
      if (config != null)
        (
          'Vigencia del QR',
          minutes > 0 ? '$minutes minutos' : 'Sin vencimiento',
        ),
      if (widget.fromSmartFlow) ('Origen', 'Propuesta de FINOVA AI'),
    ];

    return SafeArea(
      child: SingleChildScrollView(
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
            if (failed) ...[
              NoticeBox(
                errorMessage(async.error!),
                danger: true,
                actionLabel: 'Reintentar',
                onAction: () => ref.invalidate(serverConfigProvider),
              ),
              const SizedBox(height: Space.md),
            ],
            FilledButton.icon(
              onPressed: config == null
                  ? null
                  : () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: Text(switch (isSimulation) {
                true => 'Confirmar y generar QR (simulación)',
                false => 'Confirmar y generar QR CoDi',
                null => 'Confirmar y generar QR',
              }),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(widget.fromSmartFlow ? 'Volver' : 'Editar'),
            ),
          ],
        ),
      ),
    );
  }
}
