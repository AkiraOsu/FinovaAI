import 'dart:async';
import 'dart:convert';

import 'package:finova_ai/core/network/api_client.dart';
import 'package:finova_ai/core/network/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';

http.Response json(int status, Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response error(int status, String code, {String? message, Object? d}) =>
    json(status, {
      'error': {'code': code, 'message': ?message, 'details': ?d},
    });

/// Backend falso con rotación: usar dos veces el mismo refresh token cierra
/// todas las sesiones, igual que el backend real.
class RotatingServer {
  int refreshes = 0;
  bool revoked = false;
  final used = <String>{};
  String access = 'a0';
  http.Response? refreshError;

  Future<http.Response> call(http.Request r) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (r.url.path == '/v1/auth/refresh') {
      refreshes++;
      if (refreshError != null) return refreshError!;
      final token =
          (jsonDecode(r.body) as Map<String, dynamic>)['refreshToken']
              as String;
      if (!used.add(token)) revoked = true;
      if (revoked) return error(401, 'INVALID_REFRESH_TOKEN');
      access = 'a$refreshes';
      return json(200, {'accessToken': access, 'refreshToken': 'r$refreshes'});
    }
    return r.headers['Authorization'] == 'Bearer $access' && !revoked
        ? json(200, {'ok': true})
        : error(401, 'UNAUTHORIZED');
  }
}

void main() {
  late RotatingServer server;
  late MemoryStorage storage;
  late ApiClient api;
  late int expired;

  setUp(() async {
    server = RotatingServer();
    storage = MemoryStorage('r0');
    expired = 0;
    api = ApiClient(
      baseUrl: 'https://api.test',
      storage: storage,
      httpClient: MockClient(server.call),
    )..onSessionExpired = () => expired++;
    await api.saveSession({'accessToken': 'vencido', 'refreshToken': 'r0'});
  });

  test('varios 401 a la vez renuevan la sesión una sola vez', () async {
    final r = await Future.wait([for (var i = 0; i < 6; i++) api.get('/v1/x')]);
    expect(r, everyElement({'ok': true}));
    expect(server.refreshes, 1);
    expect(server.revoked, isFalse);
    expect(storage.refresh, 'r1');
  });

  test('un 401 que llega tarde no renueva otra vez', () async {
    final late401 = Completer<void>();
    var first = true;
    api = ApiClient(
      baseUrl: 'https://api.test',
      storage: storage,
      httpClient: MockClient((r) async {
        if (r.url.path == '/v1/lenta' && first) {
          first = false;
          await late401.future;
          return error(401, 'UNAUTHORIZED');
        }
        return await server.call(r);
      }),
    );
    await api.saveSession({'accessToken': 'vencido', 'refreshToken': 'r0'});
    final slow = api.get('/v1/lenta');
    await api.get('/v1/rapida');
    late401.complete();
    expect(await slow, {'ok': true});
    expect(server.refreshes, 1);
  });

  for (final status in [429, 500, 503]) {
    test('un $status al renovar no cierra la sesión', () async {
      server.refreshError = error(status, 'X', message: 'ocupado');
      await expectLater(api.get('/v1/x'), throwsA(isA<ApiException>()));
      expect(storage.refresh, 'r0');
      expect(expired, 0);
    });
  }

  test('un 401 al renovar sí termina la sesión', () async {
    server.revoked = true;
    await expectLater(
      api.get('/v1/x'),
      throwsA(
        isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue),
      ),
    );
    expect(storage.refresh, isNull);
    expect(expired, 1);
  });

  test('si no se puede guardar el token nuevo, no reusa el anterior', () async {
    storage.failWrites = true;
    await api.get('/v1/x');
    server.access = 'otro';
    await api.get('/v1/x');
    expect(server.refreshes, 2);
    expect(server.revoked, isFalse);
  });

  test('cerrar sesión durante la renovación no la revive', () async {
    final pending = api.get('/v1/x').then((_) => true, onError: (_) => false);
    await Future<void>.delayed(const Duration(milliseconds: 7));
    await api.clearSession();
    expect(await pending, isFalse);
    expect(storage.refresh, isNull);
  });

  test('una página que no es del backend cuenta como falta de red', () async {
    final portal = ApiClient(
      baseUrl: 'https://api.test',
      storage: MemoryStorage(),
      httpClient: MockClient((_) async => http.Response('<html>WiFi', 200)),
    );
    await expectLater(
      portal.get('/v1/x'),
      throwsA(
        isA<ApiException>().having((e) => e.isConnection, 'sin red', isTrue),
      ),
    );
  });

  test('avisa que el servidor tarda, menos en las consultas del QR', () async {
    final hold = Completer<http.Response>();
    final slow = ApiClient(
      baseUrl: 'https://api.test',
      storage: MemoryStorage(),
      timeout: const Duration(milliseconds: 20),
      httpClient: MockClient((_) => hold.future),
    );
    await expectLater(
      slow.get('/v1/x'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'TIMEOUT')),
    );
    expect(slow.slow.value, isFalse);
  });

  group('mensajes', () {
    String msg(int status, Map<String, dynamic>? error) =>
        ApiException.fromResponse(status, error).message;
    Map<String, dynamic> pey(String? type, [int? status]) => {
      'code': 'PAYMENT_PROVIDER_ERROR',
      'message': 'x',
      'details': {'type': ?type, 'status': ?status},
    };

    test('cuenta de Pey sin activar', () {
      expect(msg(502, pey('INVALID_STATE', 400)), contains('no está activa'));
    });
    test('límite de Pey', () {
      expect(msg(502, pey('CALL_LIMIT_REACHED', 429)), contains('límite'));
    });
    test('Pey sin respuesta y Pey con llave rechazada', () {
      expect(msg(502, pey(null)), contains('comunicarse con Pey'));
      expect(msg(502, pey(null, 401)), contains('Avisa a quien administra'));
    });
    test('detalles con otra forma no rompen la app', () {
      expect(
        msg(502, {'code': 'PAYMENT_PROVIDER_ERROR', 'details': 'texto'}),
        contains('Pey'),
      );
    });
    test('servidor arrancando', () {
      expect(msg(503, null), contains('arrancando'));
    });
    test('el límite de intentos conserva la espera que pide el backend', () {
      const text = 'Demasiados intentos con este correo. Espera 15 minutos';
      expect(msg(429, {'code': 'RATE_LIMITED', 'message': text}), text);
    });
    test('cobros reales no habilitados: mensaje del backend, sin repetir', () {
      const text =
          'Tu negocio todavía no está habilitado para cobros reales en FINOVA';
      final e = ApiException.fromResponse(403, {
        'code': 'REAL_CHARGES_NOT_ENABLED',
        'message': text,
      });
      expect(e.message, text);
      expect(e.isTransient, isFalse);
    });
  });
}
