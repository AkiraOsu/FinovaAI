import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/charts.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Reportes: ingresos por periodo, tendencia, días y horas fuertes y
/// conceptos con más ingresos. Todo sale de pagos confirmados.
class StatsPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  String _range = '7d';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(statsReportProvider(_range));
    return Scaffold(
      appBar: AppBar(
        leading: const BackOrHomeButton(),
        title: const Text('Estadísticas'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.sm,
          Space.page,
          Space.xxxl,
        ),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: '7d', label: Text('7 días')),
              ButtonSegment(value: '30d', label: Text('30 días')),
              ButtonSegment(value: '12m', label: Text('12 meses')),
            ],
            selected: {_range},
            onSelectionChanged: (s) => setState(() => _range = s.first),
          ),
          const SizedBox(height: Space.lg),
          switch (async) {
            AsyncData(:final value) => _Report(report: value),
            AsyncError(:final error) => ErrorView(
              error: error,
              onRetry: () => ref.invalidate(statsReportProvider(_range)),
            ),
            _ => const LoadingBox(height: 260),
          },
        ],
      ),
    );
  }
}

class _Report extends StatelessWidget {
  const new({required this.report});

  final StatsReport report;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final change = report.changePct;
    if (report.totals.count == 0) {
      return const FCard(
        child: EmptyState(
          icon: Icons.insights_rounded,
          title: 'Sin ventas en este periodo',
          message: 'Las estadísticas se calculan con los pagos confirmados.',
        ),
      );
    }
    final peakHours = [...report.byHour]
      ..sort((a, b) => b.count.compareTo(a.count));
    final topHours = peakHours.where((h) => h.count > 0).take(4).toList();
    final maxHour = topHours.isEmpty ? 1 : topHours.first.count;
    final weekday = [...report.byWeekday.skip(1), report.byWeekday.first];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FCard(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Ingresos', style: context.text.labelMedium),
                  ),
                  if (change != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: change >= 0 ? c.positiveSoft : c.dangerSoft,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: Text(
                        '${change >= 0 ? '↑' : '↓'} ${change.abs()}%',
                        style: context.text.labelSmall?.copyWith(
                          color: change >= 0 ? c.positiveText : c.dangerText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Space.xs),
              AmountText(
                report.totals.totalCents,
                style: context.text.displaySmall,
              ),
              Text(
                '${countLabel(report.totals.count, 'venta', 'ventas')} · '
                'ticket prom. '
                '${formatMxn(report.totals.averageTicketCents)}'
                '${change != null ? ' · vs. periodo anterior' : ''}',
                style: context.text.bodySmall,
              ),
              if (report.totals.simulatedCount > 0)
                Text(
                  countLabel(
                    report.totals.simulatedCount,
                    'pago simulado',
                    'pagos simulados',
                    prefix: 'Incluye ',
                  ),
                  style: context.text.labelSmall?.copyWith(
                    color: c.warningText,
                  ),
                ),
              const SizedBox(height: Space.lg),
              LineSeriesChart(
                points: [
                  for (final p in report.series)
                    (label: _shortLabel(p.label), value: p.totalCents),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Por día de la semana', style: context.text.titleSmall),
              const SizedBox(height: Space.md),
              BarSeriesChart(
                height: 150,
                points: [
                  for (final d in weekday)
                    (label: d.name.substring(0, 3), value: d.totalCents),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Horas pico', style: context.text.titleSmall),
              const SizedBox(height: Space.md),
              for (final h in topHours) ...[
                Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: Text(
                        '${h.name.replaceAll('h', '')}:00',
                        style: context.text.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.pill),
                        child: LinearProgressIndicator(
                          value: h.count / maxHour,
                          minHeight: 8,
                          backgroundColor: c.cardAlt,
                          color: h == topHours.first ? c.positive : c.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Text('${h.count}', style: context.text.titleSmall),
                  ],
                ),
                const SizedBox(height: Space.md),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Conceptos con más ingresos',
                style: context.text.titleSmall,
              ),
              const SizedBox(height: Space.xs),
              Text(
                'Según el concepto que escribes al cobrar.',
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Space.sm),
              for (final t in report.topConcepts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t.name,
                          style: context.text.bodyMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${t.count} · ${formatMxn(t.totalCents)}',
                        style: context.text.titleSmall,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// "2026-12-07" → "7/12"; "2026-12" → "dic".
String _shortLabel(String label) {
  final parts = label.split('-');
  if (parts.length == 2) return _months[int.parse(parts[1]) - 1];
  if (parts.length == 3) return '${int.parse(parts[2])}/${int.parse(parts[1])}';
  return label;
}
