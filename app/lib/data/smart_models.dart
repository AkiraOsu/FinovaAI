/// Modelos de FINOVA AI SmartFlow: Business Pulse, metas y propuestas.
/// Los montos llegan en centavos desde el backend.
library;

import 'package:finova_ai/data/models.dart';

int _int(Object? v) => v is num ? v.toInt() : 0;
double _double(Object? v) => v is num ? v.toDouble() : 0;

enum GoalPeriod {
  day('day', 'Hoy', 'diaria'),
  week('week', 'Esta semana', 'semanal'),
  month('month', 'Este mes', 'mensual');

  new(this.api, this.label, this.adjective);

  final String api;
  final String label;
  final String adjective;

  static GoalPeriod parse(String? v) =>
      GoalPeriod.values.firstWhere((p) => p.api == v, orElse: () => week);
}

class GoalProgress {
  const new({
    required this.period,
    required this.targetCents,
    required this.collectedCents,
    required this.pendingCents,
    required this.remainingCents,
    required this.progressPct,
    required this.reached,
    required this.daysLeft,
    required this.neededPerDayCents,
    required this.simulatedCount,
    required this.recommendations,
  });

  factory fromJson(Json j) => GoalProgress(
    period: GoalPeriod.parse(j['period'] as String?),
    targetCents: _int(j['targetCents']),
    collectedCents: _int(j['collectedCents']),
    pendingCents: _int(j['pendingCents']),
    remainingCents: _int(j['remainingCents']),
    progressPct: _double(j['progressPct']),
    reached: j['reached'] as bool? ?? false,
    daysLeft: _int(j['daysLeft']),
    neededPerDayCents: _int(j['neededPerDayCents']),
    simulatedCount: _int(j['simulatedCount']),
    recommendations: (j['recommendations'] as List? ?? const []).cast<String>(),
  );

  final GoalPeriod period;
  final int targetCents;

  /// Solo pagos confirmados por el proveedor.
  final int collectedCents;

  /// Cobros pendientes: no cuentan para la meta.
  final int pendingCents;
  final int remainingCents;
  final double progressPct;
  final bool reached;
  final int daysLeft;
  final int neededPerDayCents;
  final int simulatedCount;
  final List<String> recommendations;

  /// Avance entre 0 y 1 para barras de progreso.
  double get fraction =>
      targetCents == 0 ? 0 : (collectedCents / targetCents).clamp(0, 1);
}

enum InsightTone { positive, neutral, warning }

class Insight {
  const new({
    required this.id,
    required this.tone,
    required this.title,
    required this.text,
  });

  factory fromJson(Json j) => Insight(
    id: j['id'] as String? ?? '',
    tone: switch (j['tone']) {
      'positive' => InsightTone.positive,
      'warning' => InsightTone.warning,
      _ => InsightTone.neutral,
    },
    title: j['title'] as String? ?? '',
    text: j['text'] as String? ?? '',
  );

  final String id;
  final InsightTone tone;
  final String title;
  final String text;
}

class Pulse {
  const new({
    required this.headline,
    required this.today,
    required this.week,
    required this.month,
    required this.todayChangePct,
    required this.goals,
    required this.insights,
    required this.needsMoreData,
    required this.hasData,
  });

  factory fromJson(Json j) => Pulse(
    headline: j['headline'] as String? ?? '',
    today: Totals.fromJson(j['today'] as Json?),
    week: Totals.fromJson(j['week'] as Json?),
    month: Totals.fromJson(j['month'] as Json?),
    todayChangePct: (j['todayChangePct'] as num?)?.toDouble(),
    goals: (j['goals'] as List? ?? const [])
        .map((g) => GoalProgress.fromJson(g as Json))
        .toList(),
    insights: (j['insights'] as List? ?? const [])
        .map((i) => Insight.fromJson(i as Json))
        .toList(),
    needsMoreData: (j['needsMoreData'] as List? ?? const []).cast<String>(),
    hasData: j['hasData'] as bool? ?? false,
  );

  final String headline;
  final Totals today;
  final Totals week;
  final Totals month;
  final double? todayChangePct;
  final List<GoalProgress> goals;
  final List<Insight> insights;
  final List<String> needsMoreData;
  final bool hasData;
}

/// Propuesta de SmartFlow. Nunca es un cobro ni una meta hasta que el
/// comerciante la confirma.
sealed class Proposal {
  const new({required this.id, required this.summary});

  factory fromJson(Json j) => switch (j['kind']) {
    'goal' => GoalProposal(
      id: j['id'] as String,
      summary: j['summary'] as String? ?? '',
      period: GoalPeriod.parse(j['period'] as String?),
      targetCents: _int(j['targetCents']),
    ),
    _ => ChargeProposal(
      id: j['id'] as String,
      summary: j['summary'] as String? ?? '',
      amountCents: _int(j['amountCents']),
      concept: j['concept'] as String? ?? '',
      items: (j['items'] as List? ?? const [])
          .map(
            (i) => (
              description: (i as Json)['description'] as String? ?? '',
              quantity: _int(i['quantity']),
              unitPriceCents: _int(i['unitPriceCents']),
            ),
          )
          .toList(),
    ),
  };

  /// También es la Idempotency-Key al confirmar.
  final String id;
  final String summary;
}

typedef ProposalItem = ({String description, int quantity, int unitPriceCents});

class ChargeProposal extends Proposal {
  const new({
    required super.id,
    required super.summary,
    required this.amountCents,
    required this.concept,
    required this.items,
  });

  final int amountCents;
  final String concept;
  final List<ProposalItem> items;
}

class GoalProposal extends Proposal {
  const new({
    required super.id,
    required super.summary,
    required this.period,
    required this.targetCents,
  });

  final GoalPeriod period;
  final int targetCents;
}

/// Resultado de interpretar una instrucción escrita o dictada.
class InterpretResult {
  const new({required this.message, this.proposal});

  factory fromJson(Json j) => InterpretResult(
    message: j['message'] as String? ?? '',
    proposal: j['proposal'] is Json
        ? Proposal.fromJson(j['proposal'] as Json)
        : null,
  );

  final String message;
  final Proposal? proposal;
}
