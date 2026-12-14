import 'dart:async';
import 'dart:io';

import 'package:finova_ai/core/network/api_client.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/storage/token_storage.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/repositories.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/app_frame.dart';
import 'package:finova_ai/design/theme.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

class MemoryStorage implements TokenStorage {
  new([this.refresh]);

  String? refresh;
  String? theme;
  bool failWrites = false;
  bool failReads = false;

  @override
  Future<String?> readRefreshToken() async {
    if (failReads) throw StateError('almacenamiento dañado');
    return refresh;
  }

  @override
  Future<void> writeRefreshToken(String token) async {
    if (failWrites) throw StateError('sin espacio');
    refresh = token;
  }

  @override
  Future<void> clear() async => refresh = null;

  @override
  Future<String?> readThemeMode() async => theme;

  @override
  Future<void> writeThemeMode(String mode) async => theme = mode;
}

Charge charge({
  String id = 'c1',
  String status = 'PENDING',
  String? reason,
  bool simulated = false,
  int amount = 10000,
  List<int> paid = const [],
  List<String> flags = const [],
  Duration expiresIn = const Duration(minutes: 10),
  String qr = '{"TYP":20,"v":{"DEV":"000123/0"},"ic":{"IDC":"a1b2c3"}}',
}) {
  final now = DateTime.now();
  return Charge(
    id: id,
    amountCents: amount,
    concept: 'Dos cafés',
    status: ChargeStatus.parse(status),
    statusReason: reason,
    isSimulated: simulated,
    qrString: qr,
    reference: '6552696',
    provider: simulated ? 'simulated' : 'pey',
    createdAt: now,
    expiresAt: now.add(expiresIn),
    paidAt: status == 'SUCCEEDED' ? now : null,
    payments: [
      for (final (i, p) in paid.indexed)
        Payment(
          id: 'p$i',
          providerTransactionId: 'TX$i',
          amountCents: p,
          isSimulated: simulated,
          flags: flags,
          paidAt: now,
        ),
    ],
  );
}

/// Cobros en memoria. `current` es lo que contesta el "backend".
class FakeCharges extends ChargesRepository {
  new({this.current, this.items = const []}) : super(_noApi);

  static final _noApi = ApiClient(baseUrl: '', storage: MemoryStorage());

  Charge? current;
  List<Charge> items;
  Object? getError;
  Object? createError;

  /// Si no es nulo, `get` espera a que se complete.
  Completer<Charge>? heldGet;
  Completer<Charge>? heldCreate;

  int gets = 0;
  int lists = 0;
  final creates = <({int amount, String concept, String key})>[];
  final cancelled = <String>[];
  Charge Function()? onCancel;

  @override
  Future<Charge> create({
    required int amountCents,
    required String concept,
    required String idempotencyKey,
    String? proposalId,
  }) async {
    creates.add((amount: amountCents, concept: concept, key: idempotencyKey));
    if (heldCreate != null) return await heldCreate!.future;
    if (createError != null) throw createError! as Exception;
    return current!;
  }

  @override
  Future<Charge> get(String id, {bool polling = false}) async {
    gets++;
    if (heldGet != null) return await heldGet!.future;
    if (getError != null) throw getError! as Exception;
    return items.where((c) => c.id == id).firstOrNull ?? current!;
  }

  @override
  Future<Charge> cancel(String id) async {
    cancelled.add(id);
    return current = onCancel!();
  }

  @override
  Future<Charge> simulatePayment(String id) async => current = charge(
    id: id,
    status: 'SUCCEEDED',
    simulated: true,
    paid: [current!.amountCents],
  );

  @override
  Future<({List<Charge> items, DateTime? nextBefore})> list({
    ChargeFilter filter = const ChargeFilter(),
    DateTime? before,
    int limit = 30,
  }) async {
    lists++;
    if (getError != null) throw getError! as Exception;
    return (
      items: items
          .where((c) => filter.status == null || c.status == filter.status)
          .toList(),
      nextBefore: null,
    );
  }

  @override
  Future<List<String>> recentConcepts() async => ['Café', 'Pan dulce'];
}

class FakeInsights extends InsightsRepository {
  new({this.todayCents = 0, this.pending = 0}) : super(FakeCharges._noApi);

  int todayCents;
  int pending;
  int overviews = 0;
  Object? error;
  Completer<AssistantMessage>? heldAnswer;
  List<AssistantMessage>? lastHistory;

  @override
  Future<Overview> overview() async {
    overviews++;
    if (error != null) throw error! as Exception;
    final totals = {
      'totalCents': todayCents,
      'count': todayCents == 0 ? 0 : 1,
      'averageTicketCents': todayCents,
    };
    return Overview.fromJson({
      'today': totals,
      'week': totals,
      'month': totals,
      'last7Days': [
        for (var d = 1; d <= 7; d++)
          {'date': '2026-12-0$d', 'totalCents': d * 1000, 'count': 1},
      ],
      'pendingCharges': pending,
      'hasData': true,
    });
  }

  @override
  Future<Pulse> pulse() async => Pulse.fromJson({
    'headline': 'Hoy realizaste 1 transacción.',
    'goals': [goalJson(todayCents)],
    'insights': <Object>[],
  });

  @override
  Future<StatsReport> report(String range) async => StatsReport.fromJson({
    'range': range,
    'totals': {'totalCents': 125000, 'count': 1, 'averageTicketCents': 125000},
    'changePct': 12.5,
    'series': [
      for (var d = 1; d <= 7; d++)
        {'label': '2026-12-0$d', 'totalCents': d * 1000, 'count': 1},
    ],
    'byWeekday': [
      for (final n in [
        'domingo',
        'lunes',
        'martes',
        'miércoles',
        'jueves',
        'viernes',
        'sábado',
      ])
        {'name': n, 'totalCents': 1000, 'count': 1},
    ],
    'byHour': [
      {'hour': 9, 'totalCents': 1000, 'count': 1},
    ],
    'topConcepts': [
      {'concept': 'Dos cafés', 'totalCents': 1000, 'count': 1},
    ],
  });

  @override
  Future<AssistantMessage> ask(
    String question,
    List<AssistantMessage> history,
  ) async {
    lastHistory = history;
    if (heldAnswer != null) return await heldAnswer!.future;
    return AssistantMessage(role: 'assistant', text: 'Respuesta: $question');
  }
}

Map<String, Object> goalJson(int collected) => {
  'period': 'week',
  'targetCents': 500000,
  'collectedCents': collected,
  'remainingCents': 500000 - collected,
  'progressPct': collected / 5000,
  'recommendations': <String>[],
};

class FakeGoals extends GoalsRepository {
  new() : super(FakeCharges._noApi);

  Object? error;

  @override
  Future<List<GoalProgress>> current() async => [
    GoalProgress.fromJson(goalJson(125000)),
  ];

  @override
  Future<GoalProgress> set(GoalPeriod period, int targetCents) async {
    if (error != null) throw error! as Exception;
    return GoalProgress.fromJson(goalJson(0));
  }
}

class FakeAuth extends AuthRepository {
  new({this.signedIn = true, this.simulation = true})
    : super(FakeCharges._noApi);

  bool signedIn;
  bool simulation;
  Object? configError;
  Object? restoreError;
  Object? meError;
  Object? registerError;
  int configs = 0;
  int logouts = 0;
  int forgots = 0;
  bool canDeliver = true;
  String userId = 'u1';

  @override
  Future<ServerConfig> config() async {
    configs++;
    if (configError != null) throw configError! as Exception;
    return ServerConfig(
      isSimulation: simulation,
      paymentProvider: simulation ? 'Simulación' : 'Pey (CoDi)',
      chargeExpirationSeconds: 600,
    );
  }

  @override
  Future<bool> restore() async {
    if (restoreError != null) throw restoreError! as Exception;
    return signedIn;
  }

  @override
  Future<(AppUser, Business?)> me() async {
    if (meError != null) throw meError! as Exception;
    return (
      AppUser(id: userId, email: 'ana@tienda.mx', fullName: 'Ana López'),
      const Business(id: 'b1', name: 'Panadería La Espiga de Oro'),
    );
  }

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    if (registerError != null) throw registerError! as Exception;
  }

  @override
  Future<void> logout() async => logouts++;

  @override
  Future<({String message, String? devToken, bool canDeliver})> forgotPassword(
    String email,
  ) async {
    forgots++;
    return (
      message: 'Si el correo está registrado, recibirás instrucciones.',
      devToken: null,
      canDeliver: canDeliver,
    );
  }
}

const offline = ApiException.network();

/// App completa con repositorios falsos.
class TestApp {
  new({
    FakeCharges? charges,
    FakeInsights? insights,
    FakeAuth? auth,
    FakeGoals? goals,
  }) : charges = charges ?? FakeCharges(),
       insights = insights ?? FakeInsights(),
       auth = auth ?? FakeAuth(),
       goals = goals ?? FakeGoals();

  final FakeCharges charges;
  final FakeInsights insights;
  final FakeAuth auth;
  final FakeGoals goals;
  final slow = ValueNotifier(false);

  late final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStorageProvider.overrideWithValue(MemoryStorage()),
      authRepositoryProvider.overrideWithValue(auth),
      chargesRepositoryProvider.overrideWithValue(charges),
      insightsRepositoryProvider.overrideWithValue(insights),
      goalsRepositoryProvider.overrideWithValue(goals),
      slowServerProvider.overrideWithValue(slow),
    ],
  );

  /// Abre la app y, si se pide, navega a `route`.
  Future<void> open(
    WidgetTester tester, {
    String? route,
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    addTearDown(container.dispose);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) => MaterialApp.router(
            theme: brightness == Brightness.light
                ? AppTheme.light
                : AppTheme.dark,
            routerConfig: ref.watch(routerProvider),
            builder: (_, child) => AppFrame(slow: slow, child: child!),
          ),
        ),
      ),
    );
    await settle(tester);
    if (route != null) {
      unawaited(container.read(routerProvider).push(route));
      await settle(tester);
    }
  }
}

/// Avanza animaciones cortas. `pumpAndSettle` no termina en pantallas con
/// relojes o indicadores de carga.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Cierra la app para que no queden relojes vivos al terminar la prueba.
Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// Pruebas con la tipografía Roboto del SDK: la de prueba de Flutter mide el
/// doble de ancho y marcaría desbordes que no existen.
Future<void> setUpFonts() async {
  AppTheme.useInter = false;
  await initializeDateFormatting('es_MX');
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  // Sin Roboto el texto mide el doble. Se instala con
  // `flutter precache --universal`; `flutter test` no lo hace solo.
  final fonts = {
    for (final f in Directory(
      '$root/bin/cache/artifacts/material_fonts',
    ).listSync().whereType<File>())
      f.uri.pathSegments.last.toLowerCase(): f,
  };
  for (final (family, files) in [
    ('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf']),
    ('MaterialIcons', ['materialicons-regular.otf']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = fonts[f];
      if (file == null) fail('Falta la fuente $f en Flutter');
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}
