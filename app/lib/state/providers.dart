import 'dart:async';

import 'package:finova_ai/core/config/app_config.dart';
import 'package:finova_ai/core/network/api_client.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/storage/token_storage.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/repositories.dart';
import 'package:finova_ai/data/smart_models.dart';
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

/// Modo de pagos del backend. Mientras `isSimulation` sea true, la app
/// muestra la franja "SIMULACIÓN".
final serverConfigProvider = FutureProvider<ServerConfig>(
  (ref) => ref.watch(authRepositoryProvider).config(),
);

// ─── Sesión ────────────────────────────────────────────────────────

enum SessionStatus { loading, offline, signedOut, needsBusiness, ready }

@immutable
class SessionState {
  const new(this.status, {this.user, this.business});

  final SessionStatus status;
  final AppUser? user;
  final Business? business;
}

class SessionController extends Notifier<SessionState> {
  AuthRepository get _auth => ref.read(authRepositoryProvider);

  @override
  SessionState build() {
    ref.read(apiClientProvider).onSessionExpired = () {
      state = const SessionState(SessionStatus.signedOut);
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
        state = const SessionState(SessionStatus.signedOut);
        return;
      }
      await _loadProfile();
    } on ApiException catch (e) {
      state = SessionState(
        e.code == 'NETWORK_ERROR'
            ? SessionStatus.offline
            : SessionStatus.signedOut,
      );
    }
  }

  Future<void> login(String email, String password) async {
    await _auth.login(email, password);
    await _loadProfile();
  }

  Future<void> register(String name, String email, String password) async {
    await _auth.register(fullName: name, email: email, password: password);
    await _loadProfile();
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

final recentChargesProvider = FutureProvider.autoDispose<List<Charge>>(
  (ref) async =>
      (await ref.watch(chargesRepositoryProvider).list(limit: 5)).items,
);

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

/// Refresca el dashboard, el pulso y las metas después de registrar una
/// venta o cambiar una meta.
void refreshSalesData(WidgetRef ref) {
  ref
    ..invalidate(overviewProvider)
    ..invalidate(recentChargesProvider)
    ..invalidate(pulseProvider)
    ..invalidate(goalsProvider);
}
