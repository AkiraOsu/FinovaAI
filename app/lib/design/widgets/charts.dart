import 'dart:math' as math;

import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

typedef ChartPoint = ({String label, num value});

String _fmt(num v, String unit) =>
    unit == 'cents' ? formatMxnShort(v.round()) : '${v.round()}';

/// Barras pequeñas para tarjetas del dashboard (sin ejes).
class MiniBars extends StatelessWidget {
  const new({required this.values, super.key, this.height = 40});

  final List<num> values;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final maxV = values.fold<num>(0, math.max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, v) in values.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: AnimatedContainer(
                duration: Motion.base,
                height: maxV == 0 ? 4 : math.max(4, height * (v / maxV)),
                decoration: BoxDecoration(
                  color: i == values.length - 1 ? c.positive : c.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Gráfica de barras con etiquetas.
class BarSeriesChart extends StatelessWidget {
  const new({
    required this.points,
    super.key,
    this.unit = 'cents',
    this.height = 180,
    this.highlightMax = true,
  });

  final List<ChartPoint> points;
  final String unit;
  final double height;
  final bool highlightMax;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    if (points.isEmpty) return SizedBox(height: height);
    final maxV = points.map((p) => p.value).fold<num>(0, math.max);
    final every = (points.length / 7).ceil();
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          maxY: maxV == 0 ? 1 : maxV * 1.15,
          alignment: BarChartAlignment.spaceAround,
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: false),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => c.hero,
              getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                '${points[group.x].label}\n${_fmt(rod.toY, unit)}',
                context.text.labelMedium!.copyWith(color: c.onHero),
              ),
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            topTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i % every != 0 || i >= points.length) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      points[i].label,
                      style: context.text.labelSmall,
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (final (i, p) in points.indexed)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: p.value.toDouble(),
                    width: points.length > 14 ? 6 : 16,
                    color: highlightMax && p.value == maxV && maxV > 0
                        ? c.positive
                        : c.text.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(6),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: maxV == 0 ? 1 : maxV * 1.15,
                      color: c.cardAlt,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Línea de tendencia con área suave.
class LineSeriesChart extends StatelessWidget {
  const new({
    required this.points,
    super.key,
    this.unit = 'cents',
    this.height = 180,
  });

  final List<ChartPoint> points;
  final String unit;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    if (points.isEmpty) return SizedBox(height: height);
    final maxV = points.map((p) => p.value).fold<num>(0, math.max);
    final every = math.max(1, (points.length / 5).ceil());
    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxV == 0 ? 1 : maxV * 1.2,
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => c.hero,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${points[s.x.toInt()].label}\n${_fmt(s.y, unit)}',
                    context.text.labelMedium!.copyWith(color: c.onHero),
                  ),
              ],
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            topTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: every.toDouble(),
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i >= points.length) return const SizedBox.shrink();
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      points[i].label,
                      style: context.text.labelSmall,
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (final (i, p) in points.indexed)
                  FlSpot(i.toDouble(), p.value.toDouble()),
              ],
              isCurved: true,
              curveSmoothness: 0.25,
              preventCurveOverShooting: true,
              color: c.positive,
              barWidth: 2.6,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    c.positive.withValues(alpha: 0.22),
                    c.positive.withValues(alpha: 0),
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
