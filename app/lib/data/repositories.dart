import 'dart:async';

import 'package:finova_ai/core/network/api_client.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:flutter/foundation.dart';

/// Autenticación, perfil y negocio.
class AuthRepository {
  new(this._api);

  final ApiClient _api;

  Future<ServerConfig> config() async =>
      ServerConfig.fromJson(await _api.get('/v1/config'));

  Future<void> login(String email, String password) async {
    final s = await _api.post(
      '/v1/auth/login',
      body: {'email': email, 'password': password},
    );
    await _api.saveSession(s);
  }

  Future<void> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final s = await _api.post(
      '/v1/auth/register',
      body: {'fullName': fullName, 'email': email, 'password': password},
    );
    await _api.saveSession(s);
  }

  /// Intenta recuperar la sesión guardada. `false` si no hay sesión.
  Future<bool> restore() => _api.refreshSession();

  Future<(AppUser, Business?)> me() async {
    final j = await _api.get('/v1/me');
    final business = j['business'];
    return (
      AppUser.fromJson(j['user'] as Json),
      business is Json ? Business.fromJson(business) : null,
    );
  }

  Future<Business> saveBusiness({
    required String name,
    String? category,
    String? rfc,
  }) async => Business.fromJson(
    await _api.put(
      '/v1/business',
      body: {'name': name, 'category': category, 'rfc': rfc},
    ),
  );

  /// `canDeliver` es false cuando el servidor no tiene envío de correos: el
  /// código nunca va a llegar. `devToken` solo llega en desarrollo.
  Future<({String message, String? devToken, bool canDeliver})> forgotPassword(
    String email,
  ) async {
    final j = await _api.post(
      '/v1/auth/password/forgot',
      body: {'email': email},
    );
    return (
      message: j['message'] as String? ?? '',
      devToken: j['devResetToken'] as String?,
      canDeliver: j['emailDelivery'] != 'not_configured',
    );
  }

  Future<void> resetPassword(String token, String password) => _api.post(
    '/v1/auth/password/reset',
    body: {'token': token, 'password': password},
  );

  /// Primero se borra la sesión del dispositivo, aunque no haya red. El aviso
  /// al backend va aparte: si no llega, el código de sesión vence solo.
  Future<void> logout() async {
    final refresh = await _api.readRefreshToken();
    await _api.clearSession();
    if (refresh != null) unawaited(_revoke(refresh));
  }

  Future<void> _revoke(String refreshToken) async {
    try {
      await _api.post('/v1/auth/logout', body: {'refreshToken': refreshToken});
    } on ApiException {
      // Sin red no se puede avisar; la sesión local ya se borró.
    }
  }
}

/// Filtros del historial.
@immutable
class ChargeFilter {
  const new({this.status, this.from, this.search = ''});

  final ChargeStatus? status;
  final DateTime? from;
  final String search;

  ChargeFilter copyWith({
    ChargeStatus? Function()? status,
    DateTime? Function()? from,
    String? search,
  }) => ChargeFilter(
    status: status != null ? status() : this.status,
    from: from != null ? from() : this.from,
    search: search ?? this.search,
  );

  @override
  bool operator ==(Object other) =>
      other is ChargeFilter &&
      other.status == status &&
      other.from == from &&
      other.search == search;

  @override
  int get hashCode => Object.hash(status, from, search);
}

class ChargesRepository {
  new(this._api);

  final ApiClient _api;

  /// Crea un cobro. La `idempotencyKey` evita cobros duplicados si la red
  /// falla y la app reintenta.
  Future<Charge> create({
    required int amountCents,
    required String concept,
    required String idempotencyKey,
    String? proposalId,
  }) async => Charge.fromJson(
    await _api.post(
      '/v1/charges',
      body: {
        'amountCents': amountCents,
        'concept': concept,
        if (proposalId != null) ...{
          'source': 'smartflow',
          'proposalId': proposalId,
        },
      },
      headers: {'Idempotency-Key': idempotencyKey},
    ),
  );

  /// Conceptos usados recientemente, del más frecuente al menos frecuente.
  Future<List<String>> recentConcepts() async =>
      ((await _api.get('/v1/charges/concepts'))['items'] as List? ?? const [])
          .cast<String>();

  /// Detalle de un cobro. En el backend también busca pagos nuevos en Pey y
  /// aplica el vencimiento. Con `polling` el límite de espera es corto, para
  /// avisar pronto si se perdió la conexión.
  Future<Charge> get(String id, {bool polling = false}) async =>
      Charge.fromJson(
        await _api.get(
          '/v1/charges/$id',
          timeout: polling ? const Duration(seconds: 25) : null,
          background: polling,
        ),
      );

  /// Consulta uno por uno los cobros que siguen pendientes. El backend solo
  /// vence un cobro o busca su pago cuando alguien pide el detalle.
  Future<List<Charge>> settle(
    List<Charge> items, {
    bool onlyOverdue = false,
    int max = 10,
  }) async {
    final now = DateTime.now();
    final ids = items
        .where((c) => c.isPending)
        .where((c) => !onlyOverdue || (c.expiresAt?.isBefore(now) ?? false))
        .take(max)
        .map((c) => c.id)
        .toSet();
    if (ids.isEmpty) return items;
    return await Future.wait([
      for (final c in items)
        if (ids.contains(c.id))
          get(c.id, polling: true).onError<Exception>((_, _) => c)
        else
          Future.syncValue(c),
    ]);
  }

  Future<Charge> cancel(String id) async =>
      Charge.fromJson(await _api.post('/v1/charges/$id/cancel'));

  /// Solo funciona cuando el backend está en modo SIMULACIÓN.
  Future<Charge> simulatePayment(String id) async =>
      Charge.fromJson(await _api.post('/v1/charges/$id/simulate-payment'));

  Future<({List<Charge> items, DateTime? nextBefore})> list({
    ChargeFilter filter = const ChargeFilter(),
    DateTime? before,
    int limit = 30,
  }) async {
    final j = await _api.get(
      '/v1/charges',
      query: {
        'status': filter.status?.api,
        'from': filter.from?.toUtc().toIso8601String(),
        'search': filter.search.trim(),
        'before': before?.toUtc().toIso8601String(),
        'limit': '$limit',
      },
    );
    final items = (j['items'] as List? ?? const [])
        .map((c) => Charge.fromJson(c as Json))
        .toList();
    final next = j['nextBefore'];
    return (
      items: items,
      nextBefore: next is String ? DateTime.tryParse(next) : null,
    );
  }
}

/// Historial que acepta el backend: hasta 20 mensajes de 2,000 caracteres.
/// Los avisos de error de la app no forman parte de la conversación.
List<Json> assistantHistory(List<AssistantMessage> messages) {
  final valid = messages.where((m) => m.source != 'error').toList();
  return [
    for (final m in valid.skip(valid.length > 20 ? valid.length - 20 : 0))
      {
        'role': m.role,
        'content': m.text.length > 2000 ? m.text.substring(0, 2000) : m.text,
      },
  ];
}

class InsightsRepository {
  new(this._api);

  final ApiClient _api;

  Future<Overview> overview() async =>
      Overview.fromJson(await _api.get('/v1/stats/overview'));

  Future<StatsReport> report(String range) async => StatsReport.fromJson(
    await _api.get('/v1/stats/report', query: {'range': range}),
  );

  Future<Pulse> pulse() async =>
      Pulse.fromJson(await _api.get('/v1/insights/pulse'));

  /// Interpreta una instrucción ("Cobra 185 por dos cafés"). No crea nada.
  Future<InterpretResult> interpret(String text) async =>
      InterpretResult.fromJson(
        await _api.post('/v1/smartflow/interpret', body: {'text': text}),
      );

  Future<AssistantMessage> ask(
    String question,
    List<AssistantMessage> history,
  ) async {
    final j = await _api.post(
      '/v1/assistant/messages',
      body: {'question': question, 'history': assistantHistory(history)},
    );
    return AssistantMessage(
      role: 'assistant',
      text: j['text'] as String? ?? '',
      source: j['source'] as String?,
      charts: (j['charts'] as List? ?? const [])
          .map((c) => ChartSpec.fromJson(c as Json))
          .toList(),
      proposals: (j['proposals'] as List? ?? const [])
          .map((p) => Proposal.fromJson(p as Json))
          .toList(),
    );
  }
}

class GoalsRepository {
  new(this._api);

  final ApiClient _api;

  Future<List<GoalProgress>> current() async =>
      ((await _api.get('/v1/goals'))['items'] as List? ?? const [])
          .map((g) => GoalProgress.fromJson(g as Json))
          .toList();

  Future<GoalProgress> set(GoalPeriod period, int targetCents) async =>
      GoalProgress.fromJson(
        await _api.put(
          '/v1/goals',
          body: {'period': period.api, 'targetCents': targetCents},
        ),
      );

  Future<void> remove(GoalPeriod period) async {
    await _api.delete('/v1/goals/${period.api}');
  }
}
