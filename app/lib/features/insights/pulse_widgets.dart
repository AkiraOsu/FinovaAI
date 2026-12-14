import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Business Pulse en el dashboard: metas activas y recomendaciones con
/// datos reales del negocio.
class PulseSection extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pulse = ref.watch(pulseProvider);
    return switch (pulse) {
      AsyncValue(hasValue: true, :final value?) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Metas',
            action: value.goals.isEmpty ? 'Crear' : 'Ver metas',
            onAction: () => context.push(Routes.goals),
          ),
          if (value.goals.isEmpty)
            FCard(
              onTap: () => context.push(Routes.goals),
              child: Row(
                children: [
                  Icon(Icons.flag_outlined, color: context.finova.positive),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      'Define cuánto quieres vender hoy, esta semana o este '
                      'mes y FINOVA te dirá cuánto falta.',
                      style: context.text.bodyMedium,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final g in value.goals) ...[
              GoalProgressCard(
                goal: g,
                compact: true,
                onTap: () => context.push(Routes.goals),
              ),
              const SizedBox(height: Space.sm),
            ],
          const SizedBox(height: Space.lg),
          const SectionTitle('Business Pulse'),
          PulseCard(pulse: value),
        ],
      ),
      // El inicio ya muestra su propio error; aquí se ofrece reintentar.
      AsyncError(:final error) => FCard(
        child: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(pulseProvider),
        ),
      ),
      _ => const LoadingBox(height: 160),
    };
  }
}

class PulseCard extends StatelessWidget {
  const new({required this.pulse, super.key});

  final Pulse pulse;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final insights = pulse.insights.take(4).toList();
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: c.positive),
              const SizedBox(width: Space.xs),
              Text('Hoy en tu negocio', style: context.text.titleSmall),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(pulse.headline, style: context.text.bodyMedium),
          for (final i in insights) ...[
            const SizedBox(height: Space.md),
            InsightRow(insight: i),
          ],
          if (insights.isEmpty && pulse.needsMoreData.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Text(
              pulse.needsMoreData.first,
              style: context.text.bodySmall?.copyWith(color: c.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class InsightRow extends StatelessWidget {
  const new({required this.insight, super.key});

  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final (icon, color) = switch (insight.tone) {
      InsightTone.positive => (Icons.trending_up_rounded, c.positive),
      InsightTone.warning => (Icons.warning_amber_rounded, c.warning),
      InsightTone.neutral => (Icons.lightbulb_outline_rounded, c.muted),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(insight.title, style: context.text.labelMedium),
              Text(insight.text, style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// Avance de una meta. Solo cuenta dinero confirmado; lo pendiente se muestra
/// aparte.
class GoalProgressCard extends StatelessWidget {
  const new({
    required this.goal,
    super.key,
    this.compact = false,
    this.onTap,
    this.onDelete,
  });

  final GoalProgress goal;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  int get _decimals => goal.progressPct % 1 == 0 ? 0 : 1;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final color = goal.reached ? c.positiveText : c.text;
    return FCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Meta ${goal.period.adjective}',
                  style: context.text.titleSmall,
                ),
              ),
              Text(
                '${goal.progressPct.toStringAsFixed(_decimals)}%',
                style: context.text.titleSmall?.copyWith(color: color),
              ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Quitar meta',
                  onPressed: onDelete,
                  icon: Icon(Icons.close_rounded, color: c.muted, size: 20),
                ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Semantics(
            label:
                'Llevas ${formatMxn(goal.collectedCents)} de '
                '${formatMxn(goal.targetCents)}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: LinearProgressIndicator(
                value: goal.fraction,
                minHeight: 10,
                backgroundColor: c.cardAlt,
                color: c.positive,
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(
            '${formatMxn(goal.collectedCents)} cobrados de '
            '${formatMxn(goal.targetCents)}',
            style: context.text.bodyMedium,
          ),
          if (goal.pendingCents > 0)
            Text(
              '${formatMxn(goal.pendingCents)} pendientes (aún no cuentan)',
              style: context.text.bodySmall?.copyWith(color: c.warningText),
            ),
          if (goal.simulatedCount > 0)
            Text(
              countLabel(
                goal.simulatedCount,
                'pago simulado',
                'pagos simulados',
                prefix: 'Incluye ',
              ),
              style: context.text.labelSmall?.copyWith(color: c.warningText),
            ),
          if (goal.recommendations.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            for (final r
                in compact
                    ? goal.recommendations.take(1)
                    : goal.recommendations)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  r,
                  style: context.text.bodySmall?.copyWith(color: c.muted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
