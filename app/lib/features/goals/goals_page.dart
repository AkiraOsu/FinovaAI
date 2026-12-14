import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/insights/pulse_widgets.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Smart Goals: metas de ventas por día, semana o mes, medidas solo con
/// pagos confirmados.
class GoalsPage extends ConsumerWidget {
  const new({super.key});

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    GoalPeriod period,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(goalsRepositoryProvider).remove(period);
      refreshSalesData(container);
    } on Exception catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const BackOrHomeButton(),
        title: const Text('Metas de ventas'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showGoalEditor(context, ref),
        icon: const Icon(Icons.flag_rounded),
        label: const Text('Nueva meta'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(goalsProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Space.page,
            Space.md,
            Space.page,
            96,
          ),
          children: [
            Text(
              'Solo cuentan los pagos confirmados por el banco. Los cobros '
              'pendientes se muestran aparte.',
              style: context.text.bodySmall?.copyWith(
                color: context.finova.muted,
              ),
            ),
            const SizedBox(height: Space.md),
            switch (goals) {
              AsyncData(:final value) when value.isEmpty => EmptyState(
                icon: Icons.flag_outlined,
                title: 'Sin metas activas',
                message:
                    'Crea una meta o escríbele al asistente: '
                    r'"Quiero vender $5,000 esta semana".',
                actionLabel: 'Nueva meta',
                onAction: () => showGoalEditor(context, ref),
              ),
              AsyncData(:final value) => Column(
                children: [
                  for (final g in value) ...[
                    GoalProgressCard(
                      goal: g,
                      onTap: () => showGoalEditor(context, ref, current: g),
                      onDelete: () => _remove(context, ref, g.period),
                    ),
                    const SizedBox(height: Space.md),
                  ],
                ],
              ),
              AsyncError(:final error) => ErrorView(
                error: error,
                onRetry: () => ref.invalidate(goalsProvider),
              ),
              _ => const LoadingBox(height: 200),
            },
          ],
        ),
      ),
    );
  }
}

/// Crea o cambia la meta del periodo actual.
Future<void> showGoalEditor(
  BuildContext context,
  WidgetRef ref, {
  GoalProgress? current,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _GoalEditor(current: current),
);

class _GoalEditor extends ConsumerStatefulWidget {
  const new({this.current});

  final GoalProgress? current;

  @override
  ConsumerState<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends ConsumerState<_GoalEditor> {
  late GoalPeriod _period = widget.current?.period ?? GoalPeriod.week;
  late final _amount = TextEditingController(
    text: widget.current == null
        ? ''
        : (widget.current!.targetCents / 100).toStringAsFixed(
            widget.current!.targetCents % 100 == 0 ? 0 : 2,
          ),
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _cents {
    final v = double.tryParse(_amount.text.replaceAll(',', ''));
    if (v == null || v < 1) return null;
    return (v * 100).round();
  }

  Future<void> _save() async {
    final cents = _cents;
    if (cents == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(goalsRepositoryProvider).set(_period, cents);
      refreshSalesData(container);
      if (mounted) Navigator.of(context).pop();
    } on Exception catch (e) {
      // Dentro de la hoja: un SnackBar quedaría detrás de ella.
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cents = _cents;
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
          Text('Meta de ventas', style: context.text.titleLarge),
          const SizedBox(height: Space.md),
          SegmentedButton<GoalPeriod>(
            segments: [
              for (final p in GoalPeriod.values)
                ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            ],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixText: r'$ ',
              hintText: '5,000',
              labelText: 'Monto a vender',
            ),
          ),
          if (cents != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              'Meta: ${formatMxn(cents)} ${_period.label.toLowerCase()}',
              style: context.text.bodySmall,
            ),
          ],
          const SizedBox(height: Space.lg),
          if (_error != null) ...[
            NoticeBox(_error!, danger: true),
            const SizedBox(height: Space.md),
          ],
          FilledButton(
            onPressed: cents == null || _busy ? null : _save,
            child: Text(widget.current == null ? 'Guardar meta' : 'Actualizar'),
          ),
        ],
      ),
    );
  }
}
