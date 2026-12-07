import 'dart:async';

import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/amount_input.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Paso 1 del cobro: el comerciante escribe el monto y el concepto.
class AmountPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AmountPage> createState() => _AmountPageState();
}

class _AmountPageState extends ConsumerState<AmountPage> {
  AmountInput _amount = const AmountInput();
  final _concept = TextEditingController();
  bool _busy = false;

  /// Llave de idempotencia de este intento: si la red falla y se reintenta,
  /// el backend devuelve el mismo cobro en lugar de crear otro.
  String _idempotencyKey = const Uuid().v4();

  @override
  void dispose() {
    _concept.dispose();
    super.dispose();
  }

  void _press(String key) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _amount = _amount.press(key);
      _idempotencyKey = const Uuid().v4();
    });
  }

  Future<void> _create() async {
    if (!_amount.isValid || _busy) return;
    setState(() => _busy = true);
    try {
      final charge = await ref
          .read(chargesRepositoryProvider)
          .create(
            amountCents: _amount.cents,
            concept: _concept.text.trim(),
            idempotencyKey: _idempotencyKey,
          );
      refreshSalesData(ref);
      if (mounted) context.pushReplacement(Routes.chargeQr(charge.id));
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final isSimulation =
        ref.watch(serverConfigProvider).value?.isSimulation ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nuevo cobro'),
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (isSimulation) const SimulationBanner(compact: true),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                child: Column(
                  children: [
                    const Spacer(),
                    Semantics(
                      liveRegion: true,
                      label: 'Monto ${formatMxn(_amount.cents)}',
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AmountText(
                          _amount.cents,
                          style: context.text.displayLarge?.copyWith(
                            color: _amount.cents == 0 ? c.muted : c.text,
                          ),
                          centsColor: c.muted,
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    TextField(
                      controller: _concept,
                      onChanged: (_) => _idempotencyKey = const Uuid().v4(),
                      maxLength: 40,
                      textAlign: TextAlign.center,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Concepto (opcional)',
                        counterText: '',
                        prefixIcon: Icon(Icons.sell_outlined, color: c.muted),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final add in [5000, 10000, 50000])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ActionChip(
                              label: Text('+ ${formatMxn(add).split('.')[0]}'),
                              onPressed: () =>
                                  setState(() => _amount = _amount.add(add)),
                            ),
                          ),
                      ],
                    ),
                    const Spacer(),
                    _Keypad(onKey: _press),
                    const SizedBox(height: Space.md),
                    FilledButton.icon(
                      onPressed: _amount.isValid && !_busy ? _create : null,
                      icon: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.qr_code_2_rounded),
                      label: Text(
                        isSimulation
                            ? 'Generar QR (simulación)'
                            : 'Generar QR CoDi',
                      ),
                    ),
                    const SizedBox(height: Space.sm),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const new({required this.onKey});

  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'];
    final c = context.finova;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: Space.sm,
      crossAxisSpacing: Space.sm,
      childAspectRatio: 2.3,
      children: [
        for (final k in keys)
          Material(
            color: c.card,
            borderRadius: BorderRadius.circular(Radii.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: () => onKey(k),
              child: Center(
                child: k == '⌫'
                    ? Icon(
                        Icons.backspace_outlined,
                        color: c.text,
                        semanticLabel: 'Borrar',
                      )
                    : Text(k, style: context.text.titleLarge),
              ),
            ),
          ),
      ],
    );
  }
}
