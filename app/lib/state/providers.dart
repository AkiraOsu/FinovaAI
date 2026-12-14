import 'dart:async';

import 'package:finova_ai/core/config/app_config.dart';
import 'package:finova_ai/core/network/api_client.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/storage/token_storage.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/repositories.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

// ─── Infraestructura ───────────────────────────────────────────────

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    baseUrl: AppConfig.apiBaseUrl,
    storage: ref.watch(tokenStorageProvider),
  ),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(apiClientProvider)),
);

final chargesRepositoryProvider = Provider<ChargesRepository>(
  (ref) => ChargesRepository(ref.watch(apiClientProvider)),
);

final insightsRepositoryProvider = Provider<InsightsRepository>(
  (ref) => InsightsRepository(ref.watch(apiClientProvider)),
);

final goalsRepositoryProvider = Provider<GoalsRepository>(
  (ref) => GoalsRepository(ref.watch(apiClientProvider)),
);

/// Reintento automático de las consultas: dos veces y solo si el error puede
/// resolverse solo. Las pantallas muestran el error mientras tanto.
Duration? retryTransient(int count, Object error) =>
    error is ApiException && error.isTransient && count < 2
    ? Duration(seconds: 2 * (count + 1))
    : null;

/// `true` mientras el servidor tarda en responder (puede estar arrancando).
final slowServerProvider = Provider<ValueListenable<bool>>(
  (ref) => ref.watch(apiClientProvider).slow,
);

/// Modo de pagos del backend. Mientras `isSimulation` sea true, la app
/// muestra la franja "SIMULACIÓN". Puede cambiar con la app abierta: se
/// vuelve a pedir al volver a la app y antes de confirmar cada cobro.
final serverConfigProvider = FutureProvider<ServerConfig>(
  (ref) => ref.watch(authRepositoryProvider).config(),
);

// ─── Sesión ────────────────────────────────────────────────────────

enum SessionStatus { loading, offline, signedOut, needsBusiness, ready }

@immutable
class SessionState {
  const new(this.status, {this.user, this.business, this.expired = false});

  final SessionStatus status;
  final AppUser? user;
  final Business? business;

  /// La sesión terminó sin que el usuario la cerrara.
  final bool expired;
}

class SessionController extends Notifier<SessionState> {
  AuthRepository get _auth => ref.read(authRepositoryProvider);

  @override
  SessionState build() {
    ref.read(apiClientProvider).onSessionExpired = () {
      state = const SessionState(SessionStatus.signedOut, expired: true);
    };
    unawaited(Future.microtask(bootstrap));
    return const SessionState(SessionStatus.loading);
  }

  /// Recupera la sesión guardada al abrir la app.
  Future<void> bootstrap() async {
    state = const SessionState(SessionStatus.loading);
    try {
      final restored = await _auth.restore();
      if (!restored) {
        // `onSessionExpired` ya la marcó como terminada si el backend la
        // rechazó; aquí solo falta el caso de no tener sesión.
        if (state.status != SessionStatus.signedOut) {
          state = const SessionState(SessionStatus.signedOut);
        }
        return;
      }
      await _loadProfile();
    } on Exception catch (e) {
      _failed(e);
    }
  }

  /// Solo un 401 termina la sesión. Cualquier otro fallo se puede reintentar.
  void _failed(Exception e) {
    state = e is ApiException && e.isUnauthorized
        ? const SessionState(SessionStatus.signedOut, expired: true)
        : const SessionState(SessionStatus.offline);
  }

  Future<void> login(String email, String password) async {
    await _auth.login(email, password);
    await _enter();
  }

  Future<void> register(String name, String email, String password) async {
    await _auth.register(fullName: name, email: email, password: password);
    await _enter();
  }

  Future<void> saveBusiness({
    required String name,
    String? category,
    String? rfc,
  }) async {
    final business = await _auth.saveBusiness(
      name: name,
      category: category,
      rfc: rfc,
    );
    state = SessionState(
      SessionStatus.ready,
      user: state.user,
      business: business,
    );
  }

  Future<void> logout() async {
    await _auth.logout();
    state = const SessionState(SessionStatus.signedOut);
  }

  /// La cuenta ya existe y hay sesión. Si falla la carga del perfil se pasa a
  /// la pantalla de reintento, para no pedir otra vez el registro.
  Future<void> _enter() async {
    try {
      await _loadProfile();
    } on Exception catch (e) {
      _failed(e);
    }
  }

  Future<void> _loadProfile() async {
    final (user, business) = await _auth.me();
    state = SessionState(
      business == null ? SessionStatus.needsBusiness : SessionStatus.ready,
      user: user,
      business: business,
    );
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

// ─── Preferencias ──────────────────────────────────────────────────

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    unawaited(_load());
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final saved = await ref.read(tokenStorageProvider).readThemeMode();
    final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
    if (mode != null) state = mode;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(tokenStorageProvider).writeThemeMode(mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

// ─── Datos de pantallas ────────────────────────────────────────────

final overviewProvider = FutureProvider.autoDispose<Overview>(
  (ref) => ref.watch(insightsRepositoryProvider).overview(),
);

/// Últimos cobros. Los pendientes se consultan en detalle porque el backend
/// solo aplica el vencimiento (y busca el pago en Pey) al pedir el detalle.
final recentChargesProvider = FutureProvider.autoDispose<List<Charge>>((
  ref,
) async {
  final repo = ref.watch(chargesRepositoryProvider);
  final items = (await repo.list(limit: 5)).items;
  final settled = await repo.settle(items);
  final changed = [
    for (final (i, c) in settled.indexed)
      if (c.status != items[i].status) c,
  ];
  if (changed.isNotEmpty && ref.mounted) ref.invalidate(overviewProvider);
  return settled;
});

final statsReportProvider = FutureProvider.autoDispose
    .family<StatsReport, String>(
      (ref, range) => ref.watch(insightsRepositoryProvider).report(range),
    );

final chargeDetailProvider = FutureProvider.autoDispose.family<Charge, String>(
  (ref, id) => ref.watch(chargesRepositoryProvider).get(id),
);

/// Business Pulse: resumen del día, insights con evidencia y metas.
final pulseProvider = FutureProvider.autoDispose<Pulse>(
  (ref) => ref.watch(insightsRepositoryProvider).pulse(),
);

final goalsProvider = FutureProvider.autoDispose<List<GoalProgress>>(
  (ref) => ref.watch(goalsRepositoryProvider).current(),
);

final recentConceptsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(chargesRepositoryProvider).recentConcepts(),
);

/// Cambia cuando hay ventas o cobros nuevos. El historial guarda su propia
/// lista paginada y la vuelve a pedir cuando este número cambia.
class SalesRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final salesRevisionProvider = NotifierProvider<SalesRevision, int>(
  SalesRevision.new,
);

/// Refresca todo lo que muestra ventas: inicio, historial, detalle, metas y
/// estadísticas. Recibe el contenedor porque a veces corre después de que la
/// pantalla que la pidió ya se cerró.
void refreshSalesData(ProviderContainer container) {
  container
    ..invalidate(overviewProvider)
    ..invalidate(recentChargesProvider)
    ..invalidate(pulseProvider)
    ..invalidate(goalsProvider)
    ..invalidate(recentConceptsProvider)
    ..invalidate(chargeDetailProvider)
    ..invalidate(statsReportProvider)
    ..read(salesRevisionProvider.notifier).bump();
}

extension SalesRefresh on WidgetRef {
  void refreshSales() =>
      refreshSalesData(ProviderScope.containerOf(context, listen: false));
}
