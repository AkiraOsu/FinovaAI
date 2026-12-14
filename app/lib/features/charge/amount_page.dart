import 'dart:async';

import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/amount_input.dart';
import 'package:finova_ai/features/charge/charge_attempt.dart';
import 'package:finova_ai/features/charge/charge_confirm_sheet.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
  final _keys = FocusNode(debugLabel: 'monto');
  bool _busy = false;

  final _attempt = ChargeAttempt();

  @override
  void dispose() {
    _concept.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _press(String key) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _amount = _amount.press(key));
  }

  /// Teclado físico (web y escritorio). El campo de concepto consume sus
  /// propias teclas, así que aquí solo llegan las demás.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _busy || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final key = switch (event.logicalKey) {
      LogicalKeyboardKey.backspace => '⌫',
      LogicalKeyboardKey.numpadDecimal || LogicalKeyboardKey.comma => '.',
      LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => '=',
      _ => event.character ?? '',
    };
    if (key == '=') {
      unawaited(_continue());
    } else if (RegExp(r'^[0-9.⌫]$').hasMatch(key)) {
      _press(key);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _continue() async {
    if (!_amount.isValid || _busy) return;
    setState(() => _busy = true);
    final concept = _concept.text.trim();
    try {
      await confirmAndCreateCharge(
        context,
        amountCents: _amount.cents,
        concept: concept,
        idempotencyKey: _attempt.keyFor(_amount.cents, concept),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final isSimulation =
        ref.watch(serverConfigProvider).value?.isSimulation ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nuevo cobro'),
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Icons.close_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(Routes.home),
        ),
        actions: [
          TextButton.icon(
            onPressed: _busy ? null : _smartFlow,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Escribir'),
          ),
        ],
      ),
      body: Focus(
        focusNode: _keys,
        autofocus: true,
        includeSemantics: false,
        onKeyEvent: _onKey,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              if (isSimulation) const SimulationBanner(compact: true),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Space.page),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      // Mientras se genera el QR no se puede cambiar el monto:
                      // el QR saldría con el monto anterior.
                      child: AbsorbPointer(
                        absorbing: _busy,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Column(children: _amountAndConcept(context)),
                            _Keypad(onKey: _press),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.md,
                  Space.page,
                  Space.sm,
                ),
                child: FilledButton.icon(
                  onPressed: _amount.isValid && !_busy ? _continue : null,
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        )
                      : const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Continuar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _amountAndConcept(BuildContext context) {
    final c = context.finova;
    return [
      const SizedBox(height: Space.sm),
      Semantics(
        liveRegion: true,
        label: 'Monto ${formatMxn(_amount.cents)}',
        excludeSemantics: true,
        child: AmountText(
          _amount.cents,
          style: context.text.displayLarge?.copyWith(
            color: _amount.cents == 0 ? c.muted : c.text,
          ),
          centsColor: c.muted,
        ),
      ),
      const SizedBox(height: Space.md),
      TextField(
        controller: _concept,
        maxLength: 40,
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.sentences,
        onTapOutside: (_) => _keys.requestFocus(),
        onSubmitted: (_) => _keys.requestFocus(),
        decoration: InputDecoration(
          hintText: 'Concepto (opcional)',
          counterText: '',
          prefixIcon: Icon(Icons.sell_outlined, color: c.muted),
        ),
      ),
      _RecentConcepts(onSelected: (c) => _concept.text = c),
      const SizedBox(height: Space.sm),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: Space.sm,
        children: [
          for (final add in [5000, 10000, 50000])
            ActionChip(
              label: Text('+ ${formatMxn(add).split('.')[0]}'),
              tooltip: 'Sumar ${formatMxn(add).split('.')[0]}',
              onPressed: () => setState(() => _amount = _amount.add(add)),
            ),
        ],
      ),
      const SizedBox(height: Space.sm),
    ];
  }
}

class _Keypad extends StatelessWidget {
  const new({required this.onKey});

  final ValueChanged<String> onKey;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['.', '0', '⌫'],
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Column(
      children: [
        for (final (r, row) in _rows.indexed) ...[
          if (r > 0) const SizedBox(height: Space.sm),
          Row(
            children: [
              for (final (i, k) in row.indexed) ...[
                if (i > 0) const SizedBox(width: Space.sm),
                Expanded(
                  child: Semantics(
                    button: true,
                    excludeSemantics: true,
                    onTap: () => onKey(k),
                    label: switch (k) {
                      '⌫' => 'Borrar',
                      '.' => 'Punto decimal',
                      _ => k,
                    },
                    child: Material(
                      color: c.card,
                      borderRadius: BorderRadius.circular(Radii.md),
                      child: InkWell(
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(Radii.md),
                        onTap: () => onKey(k),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Center(
                            child: k == '⌫'
                                ? Icon(Icons.backspace_outlined, color: c.text)
                                : Text(k, style: context.text.titleLarge),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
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
      // Dentro de la hoja: un SnackBar quedaría detrás de ella.
      if (mounted) setState(() => _message = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return SingleChildScrollView(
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
            Semantics(
              liveRegion: true,
              child: Text(_message!, style: context.text.bodyMedium),
            ),
          ],
          const SizedBox(height: Space.md),
          FilledButton.icon(
            onPressed: _busy ? null : _interpret,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(_busy ? 'Interpretando…' : 'Interpretar'),
          ),
        ],
      ),
    );
  }
}
