/// Modelos de datos que devuelve el backend. Los montos siempre llegan en
/// centavos (enteros) para evitar errores de redondeo.
library;

import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/smart_models.dart';

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

int _int(Object? v) => v is num ? v.toInt() : 0;

class AppUser {
  const new({required this.id, required this.email, required this.fullName});

  factory fromJson(Json j) => AppUser(
    id: j['id'] as String,
    email: j['email'] as String,
    fullName: j['fullName'] as String? ?? '',
  );

  final String id;
  final String email;
  final String fullName;

  String get firstName => fullName.split(' ').first;
}

class Business {
  const new({
    required this.id,
    required this.name,
    this.category,
    this.rfc,
    this.verificationStatus = 'unverified',
  });

  factory fromJson(Json j) => Business(
    id: j['id'] as String,
    name: j['name'] as String,
    category: j['category'] as String?,
    rfc: j['rfc'] as String?,
    verificationStatus: j['verificationStatus'] as String? ?? 'unverified',
  );

  final String id;
  final String name;
  final String? category;
  final String? rfc;
  final String verificationStatus;
}

/// Configuración pública del backend.
class ServerConfig {
  const new({
    required this.isSimulation,
    required this.paymentProvider,
    required this.chargeExpirationSeconds,
  });

  factory fromJson(Json j) => ServerConfig(
    isSimulation: j['isSimulation'] as bool? ?? true,
    paymentProvider: j['paymentProvider'] as String? ?? 'Simulación',
    chargeExpirationSeconds: _int(j['chargeExpirationSeconds']),
  );

  final bool isSimulation;
  final String paymentProvider;
  final int chargeExpirationSeconds;
}

enum ChargeStatus {
  pending('PENDING', 'Esperando pago'),
  succeeded('SUCCEEDED', 'Pagado'),
  failed('FAILED', 'Fallido'),
  cancelled('CANCELLED', 'Cancelado');

  new(this.api, this.label);

  final String api;
  final String label;

  static ChargeStatus parse(String? v) => ChargeStatus.values.firstWhere(
    (s) => s.api == v,
    orElse: () => ChargeStatus.failed,
  );
}

class Payment {
  const new({
    required this.id,
    required this.providerTransactionId,
    required this.amountCents,
    required this.isSimulated,
    required this.flags,
    required this.paidAt,
  });

  factory fromJson(Json j) => Payment(
    id: j['id'] as String,
    providerTransactionId: j['providerTransactionId'] as String,
    amountCents: _int(j['amountCents']),
    isSimulated: j['isSimulated'] as bool? ?? false,
    flags: (j['flags'] as List?)?.cast<String>() ?? const [],
    paidAt: _date(j['paidAt']) ?? DateTime.now(),
  );

  final String id;
  final String providerTransactionId;
  final int amountCents;
  final bool isSimulated;
  final List<String> flags;
  final DateTime paidAt;
}

class Charge {
  const new({
    required this.id,
    required this.amountCents,
    required this.concept,
    required this.status,
    required this.isSimulated,
    required this.qrString,
    required this.reference,
    required this.provider,
    required this.createdAt,
    this.statusReason,
    this.providerQrId,
    this.expiresAt,
    this.paidAt,
    this.payments = const [],
    this.source = 'manual',
  });

  factory fromJson(Json j) => Charge(
    id: j['id'] as String,
    amountCents: _int(j['amountCents']),
    concept: j['concept'] as String? ?? '',
    status: ChargeStatus.parse(j['status'] as String?),
    statusReason: j['statusReason'] as String?,
    isSimulated: j['isSimulated'] as bool? ?? false,
    qrString: j['qrString'] as String? ?? '',
    reference: j['reference'] as String? ?? '',
    provider: j['provider'] as String? ?? '',
    providerQrId: j['providerQrId'] as String?,
    expiresAt: _date(j['expiresAt']),
    paidAt: _date(j['paidAt']),
    createdAt: _date(j['createdAt']) ?? DateTime.now(),
    source: j['source'] as String? ?? 'manual',
    payments:
        (j['payments'] as List?)
            ?.map((p) => Payment.fromJson(p as Json))
            .toList() ??
        const [],
  );

  final String id;
  final int amountCents;
  final String concept;
  final ChargeStatus status;
  final String? statusReason;
  final bool isSimulated;
  final String qrString;
  final String reference;
  final String provider;
  final String? providerQrId;
  final DateTime? expiresAt;
  final DateTime? paidAt;
  final DateTime createdAt;
  final List<Payment> payments;

  /// `manual` o `smartflow` (propuesta del asistente confirmada).
  final String source;

  bool get isPending => status == ChargeStatus.pending;

  bool get isExpired =>
      status == ChargeStatus.cancelled &&
      (statusReason == 'expired' || isUnverified);

  /// Venció sin que Pey contestara si hubo pago. Un pago tardío todavía puede
  /// cambiarlo a pagado.
  bool get isUnverified => statusReason == 'expired_unverified';

  /// Dinero que el proveedor confirmó para este cobro.
  int get receivedCents => payments.fold(0, (sum, p) => sum + p.amountCents);

  /// Llegó dinero, pero menos que el monto: el backend no lo da por pagado.
  bool get isPartial =>
      status != ChargeStatus.succeeded &&
      (receivedCents > 0 || statusReason == 'partial_payment');

  int get missingCents =>
      receivedCents >= amountCents ? 0 : amountCents - receivedCents;

  /// Dinero recibido de más en un cobro pagado (pago repetido o mayor).
  int get surplusCents =>
      status == ChargeStatus.succeeded && receivedCents > amountCents
      ? receivedCents - amountCents
      : 0;

  /// Estado en palabras. Pey solo documenta PENDING y PAID: "expirada" es el
  /// vencimiento del QR que FINOVA define al crearlo.
  String get statusLabel => switch (status) {
    ChargeStatus.pending => 'Esperando pago',
    ChargeStatus.succeeded => 'Pago confirmado',
    ChargeStatus.failed => 'Pago fallido',
    ChargeStatus.cancelled when isExpired => 'Solicitud expirada',
    ChargeStatus.cancelled => 'Cancelado',
  };

  String get displayConcept => concept.isEmpty ? 'Cobro CoDi' : concept;

  /// Texto del motivo de estado para el usuario.
  String? get reasonLabel => switch (statusReason) {
    _ when isPartial && receivedCents > 0 =>
      'Pago parcial: recibiste ${formatMxn(receivedCents)} de '
          '${formatMxn(amountCents)}. Faltan ${formatMxn(missingCents)}'
          '${isPending ? '' : '; cóbralos con un cobro nuevo'}',
    'expired' => 'El QR venció sin recibir pago',
    'expired_unverified' =>
      'El QR venció y no pudimos confirmar con Pey si llegó un pago',
    'cancelled_by_user' => 'Cancelado por ti',
    'partial_payment' => 'Pago parcial recibido',
    'amount_mismatch' => 'El monto pagado no coincide',
    'paid_after_cancel' => 'Pagado después de cancelar o de vencer',
    'extra_payment' => 'Llegó más de un pago',
    null => null,
    // Un motivo nuevo del backend que esta versión de la app no conoce.
    _ => 'Sin más detalles por ahora',
  };
}

class Totals {
  const new({
    required this.totalCents,
    required this.count,
    required this.averageTicketCents,
    required this.simulatedCount,
  });

  factory fromJson(Json? j) => Totals(
    totalCents: _int(j?['totalCents']),
    count: _int(j?['count']),
    averageTicketCents: _int(j?['averageTicketCents']),
    simulatedCount: _int(j?['simulatedCount']),
  );

  final int totalCents;
  final int count;
  final int averageTicketCents;
  final int simulatedCount;
}

class SeriesPoint {
  const new({
    required this.label,
    required this.totalCents,
    required this.count,
  });

  factory fromJson(Json j) => SeriesPoint(
    label: (j['label'] ?? j['date']) as String,
    totalCents: _int(j['totalCents']),
    count: _int(j['count']),
  );

  final String label;
  final int totalCents;
  final int count;
}

class Overview {
  const new({
    required this.today,
    required this.yesterday,
    required this.week,
    required this.lastWeek,
    required this.month,
    required this.lastMonth,
    required this.last7Days,
    required this.pendingCharges,
    required this.hasData,
  });

  factory fromJson(Json j) => Overview(
    today: Totals.fromJson(j['today'] as Json?),
    yesterday: Totals.fromJson(j['yesterday'] as Json?),
    week: Totals.fromJson(j['week'] as Json?),
    lastWeek: Totals.fromJson(j['lastWeek'] as Json?),
    month: Totals.fromJson(j['month'] as Json?),
    lastMonth: Totals.fromJson(j['lastMonth'] as Json?),
    last7Days: (j['last7Days'] as List? ?? const [])
        .map((p) => SeriesPoint.fromJson(p as Json))
        .toList(),
    pendingCharges: _int(j['pendingCharges']),
    hasData: j['hasData'] as bool? ?? false,
  );

  final Totals today;
  final Totals yesterday;
  final Totals week;
  final Totals lastWeek;
  final Totals month;
  final Totals lastMonth;
  final List<SeriesPoint> last7Days;
  final int pendingCharges;
  final bool hasData;
}

class NamedValue {
  const new(this.name, this.totalCents, this.count);

  final String name;
  final int totalCents;
  final int count;
}

class StatsReport {
  const new({
    required this.range,
    required this.series,
    required this.totals,
    required this.changePct,
    required this.byWeekday,
    required this.byHour,
    required this.topConcepts,
  });

  factory fromJson(Json j) {
    List<Json> list(String k) => (j[k] as List? ?? const []).cast<Json>();
    return StatsReport(
      range: j['range'] as String,
      series: list('series').map(SeriesPoint.fromJson).toList(),
      totals: Totals.fromJson(j['totals'] as Json?),
      changePct: (j['changePct'] as num?)?.toDouble(),
      byWeekday: list('byWeekday')
          .map(
            (d) => NamedValue(
              d['name'] as String,
              _int(d['totalCents']),
              _int(d['count']),
            ),
          )
          .toList(),
      byHour: list('byHour')
          .map(
            (h) => NamedValue(
              '${h['hour']}h',
              _int(h['totalCents']),
              _int(h['count']),
            ),
          )
          .toList(),
      topConcepts: list('topConcepts')
          .map(
            (t) => NamedValue(
              t['concept'] as String,
              _int(t['totalCents']),
              _int(t['count']),
            ),
          )
          .toList(),
    );
  }

  final String range;
  final List<SeriesPoint> series;
  final Totals totals;
  final double? changePct;
  final List<NamedValue> byWeekday;
  final List<NamedValue> byHour;
  final List<NamedValue> topConcepts;
}

class ChartSpec {
  const new({
    required this.type,
    required this.title,
    required this.unit,
    required this.points,
  });

  factory fromJson(Json j) => ChartSpec(
    type: j['type'] as String? ?? 'bar',
    title: j['title'] as String? ?? '',
    unit: j['unit'] as String? ?? 'cents',
    points: (j['points'] as List? ?? const [])
        .cast<Json>()
        .map((p) => (label: p['label'] as String, value: p['value'] as num))
        .toList(),
  );

  final String type;
  final String title;
  final String unit;
  final List<({String label, num value})> points;
}

class AssistantMessage {
  const new({
    required this.role,
    required this.text,
    this.charts = const [],
    this.proposals = const [],
    this.source,
  });

  final String role;
  final String text;
  final List<ChartSpec> charts;

  /// Propuestas de SmartFlow que el comerciante debe confirmar.
  final List<Proposal> proposals;

  /// `claude` o `rules` (asistente básico sin IA).
  final String? source;

  bool get isUser => role == 'user';
}
