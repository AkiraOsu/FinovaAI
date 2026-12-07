import 'dart:async';

import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/amount_input.dart';
import 'package:finova_ai/features/charge/charge_confirm_sheet.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Paso 1 del cobro: monto, concepto (escrito, elegido de los recientes o
/// dictado con SmartFlow) y confirmación antes de generar el QR.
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

  Future<void> _continue() async {
    if (!_amount.isValid || _busy) return;
    setState(() => _busy = true);
    try {
      await confirmAndCreateCharge(
        context,
        ref,
        amountCents: _amount.cents,
        concept: _concept.text.trim(),
        idempotencyKey: _idempotencyKey,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _useConcept(String concept) {
    _concept.text = concept;
    setState(() => _idempotencyKey = const Uuid().v4());
  }

  /// SmartFlow: "Cobra 185 pesos por dos cafés" llena monto y concepto.
  /// El comerciante revisa y confirma igual que un cobro manual.
  Future<void> _smartFlow() async {
    final proposal = await showModalBottomSheet<ChargeProposal>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SmartFlowSheet(),
    );
    if (proposal == null || !mounted) return;
    setState(() {
      _amount = const AmountInput().add(proposal.amountCents);
      _concept.text = proposal.concept;
      _idempotencyKey = const Uuid().v4();
    });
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
        actions: [
          TextButton.icon(
            onPressed: _smartFlow,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Escribir'),
          ),
        ],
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
                    _RecentConcepts(onSelected: _useConcept),
                    const SizedBox(height: Space.sm),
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
                      onPressed: _amount.isValid && !_busy ? _continue : null,
                      icon: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.arrow_forward_rounded),
                      label: const Text('Continuar'),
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

/// Conceptos frecuentes del negocio para elegir con un toque.
class _RecentConcepts extends ConsumerWidget {
  const new({required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final concepts = ref.watch(recentConceptsProvider).value ?? const [];
    if (concepts.isEmpty) return const SizedBox(height: Space.md);
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: concepts.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.xs),
        itemBuilder: (_, i) => Center(
          child: ChoiceChip(
            label: Text(concepts[i]),
            selected: false,
            onSelected: (_) => onSelected(concepts[i]),
          ),
        ),
      ),
    );
  }
}

/// Instrucción escrita o dictada con el micrófono del teclado.
class _SmartFlowSheet extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SmartFlowSheet> createState() => _SmartFlowSheetState();
}

class _SmartFlowSheetState extends ConsumerState<_SmartFlowSheet> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _interpret() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await ref.read(insightsRepositoryProvider).interpret(text);
      if (!mounted) return;
      final proposal = result.proposal;
      if (proposal is ChargeProposal) {
        Navigator.of(context).pop(proposal);
      } else {
        setState(
          () => _message = proposal is GoalProposal
              ? 'Eso es una meta. Créala desde el asistente o en Metas.'
              : result.message,
        );
      }
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.page,
        0,
        Space.page,
        MediaQuery.viewInsetsOf(context).bottom + Space.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Cobro con FINOVA AI', style: context.text.titleLarge),
          const SizedBox(height: Space.xs),
          Text(
            'Escribe o dicta con el micrófono del teclado. Revisarás el '
            'monto antes de generar el QR.',
            style: context.text.bodySmall?.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _text,
            autofocus: true,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _interpret(),
            decoration: const InputDecoration(
              hintText: 'Cobra 185 pesos por dos cafés y un sándwich',
              counterText: '',
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: Space.sm),
            Text(_message!, style: context.text.bodyMedium),
          ],
          const SizedBox(height: Space.md),
          FilledButton.icon(
            onPressed: _busy ? null : _interpret,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Interpretar'),
          ),
        ],
      ),
    );
  }
}
