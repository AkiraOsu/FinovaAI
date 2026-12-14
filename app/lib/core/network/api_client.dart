import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/storage/token_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Cliente HTTP del backend de FINOVA.
///
/// - Agrega el access token a cada solicitud.
/// - Si el backend responde 401, renueva la sesión una sola vez con el
///   refresh token y repite la solicitud.
/// - Convierte los errores del backend en [ApiException].
class ApiClient {
  new({
    required this.baseUrl,
    required this.storage,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 75),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final TokenStorage storage;
  final http.Client _http;

  String? _accessToken;
  Future<bool>? _refreshing;

  /// Se llama cuando la sesión ya no se puede renovar.
  void Function()? onSessionExpired;

  /// Un servidor gratuito de Render tarda 50 s o más en despertar.
  final Duration timeout;

  /// A partir de aquí se avisa que el servidor puede estar arrancando.
  static const slowAfter = Duration(seconds: 6);

  /// `true` mientras una solicitud lleva más de [slowAfter] sin respuesta.
  final ValueNotifier<bool> slow = ValueNotifier(false);
  int _slowCount = 0;

  /// Refresh token que no se pudo guardar en el dispositivo. Usar el anterior
  /// haría que el backend cierre todas las sesiones.
  String? _unsavedRefresh;

  /// Cambia cada vez que se borra la sesión.
  int _epoch = 0;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String?>? query,
    Duration? timeout,
    bool background = false,
  }) => _send(
    'GET',
    path,
    query: query,
    timeout: timeout,
    background: background,
  );

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send('POST', path, body: body, headers: headers);

  Future<Map<String, dynamic>> put(String path, {Object? body}) =>
      _send('PUT', path, body: body);

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  /// Renueva la sesión con el refresh token guardado. Devuelve `false` si no
  /// hay sesión válida.
  Future<bool> refreshSession() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  /// Solo un 401 del backend significa que la sesión terminó. Los demás
  /// errores (sin red, servidor arrancando, límite) se relanzan y la sesión
  /// guardada se conserva.
  Future<bool> _doRefresh() async {
    final refresh = await readRefreshToken();
    if (refresh == null) {
      if (_accessToken != null) {
        await clearSession();
        onSessionExpired?.call();
      }
      return false;
    }
    final epoch = _epoch;
    try {
      final session = await _send(
        'POST',
        '/v1/auth/refresh',
        body: {'refreshToken': refresh},
        retryOnUnauthorized: false,
      );
      // El usuario cerró sesión mientras se renovaba.
      if (epoch != _epoch) return false;
      await saveSession(session);
      return true;
    } on ApiException catch (e) {
      if (!e.isUnauthorized) rethrow;
      if (epoch != _epoch) return false;
      await clearSession();
      onSessionExpired?.call();
      return false;
    }
  }

  Future<String?> readRefreshToken() async {
    if (_unsavedRefresh != null) return _unsavedRefresh;
    try {
      return await storage.readRefreshToken();
    } on Object catch (e) {
      // Almacenamiento dañado o no disponible: se pide iniciar sesión.
      log('No se pudo leer la sesión guardada', error: e);
      return null;
    }
  }

  /// Guarda la sesión emitida por login, registro o renovación.
  Future<void> saveSession(Map<String, dynamic> session) async {
    _accessToken = session['accessToken'] as String?;
    final refresh = session['refreshToken'] as String?;
    if (refresh == null) return;
    _unsavedRefresh = refresh;
    try {
      await storage.writeRefreshToken(refresh);
      if (_unsavedRefresh == refresh) _unsavedRefresh = null;
    } on Object catch (e) {
      log('No se pudo guardar la sesión', error: e);
    }
  }

  Future<void> clearSession() async {
    _epoch++;
    _accessToken = null;
    _unsavedRefresh = null;
    try {
      await storage.clear();
    } on Object catch (e) {
      log('No se pudo borrar la sesión guardada', error: e);
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String?>? query,
    Map<String, String>? headers,
    Duration? timeout,
    bool background = false,
    bool retryOnUnauthorized = true,
  }) async {
    final cleanQuery = <String, String>{
      for (final e in (query ?? const <String, String?>{}).entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    final uri = Uri.parse('$baseUrl$path')
        .replace(queryParameters: cleanQuery.isEmpty ? null : cleanQuery);
    final usedToken = _accessToken;
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/json',
        if (body != null) 'Content-Type': 'application/json',
        if (usedToken != null) 'Authorization': 'Bearer $usedToken',
        ...?headers,
      });
    if (body != null) request.body = jsonEncode(body);

    final response = await _watchSlow(
      background: background,
      // El límite cubre también la descarga del cuerpo.
      () => _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout ?? this.timeout),
    );

    if (response.statusCode == 401 &&
        retryOnUnauthorized &&
        !path.startsWith('/v1/auth/')) {
      // Si otra solicitud ya renovó la sesión, basta con repetir esta.
      final alreadyRenewed = _accessToken != null && _accessToken != usedToken;
      if (alreadyRenewed || await refreshSession()) {
        return await _send(
          method,
          path,
          body: body,
          query: query,
          headers: headers,
          timeout: timeout,
          background: background,
          retryOnUnauthorized: false,
        );
      }
      throw const ApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: 'Tu sesión terminó. Vuelve a entrar con tu contraseña.',
      );
    }
    return _decode(response);
  }

  Future<http.Response> _watchSlow(
    Future<http.Response> Function() send, {
    required bool background,
  }) async {
    var counted = false;
    final timer = background
        ? null
        : Timer(slowAfter, () {
            counted = true;
            _slowCount++;
            slow.value = true;
          });
    try {
      return await send();
    } on TimeoutException {
      throw const ApiException.timeout();
    } on Exception {
      throw const ApiException.network();
    } finally {
      timer?.cancel();
      if (counted && --_slowCount == 0) slow.value = false;
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    Object? json;
    if (response.body.isNotEmpty) {
      try {
        json = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        json = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return <String, dynamic>{};
      if (json is Map<String, dynamic>) return json;
      // Un portal de WiFi o un proxy contestó en lugar del backend.
      throw const ApiException.network();
    }
    final error = json is Map<String, dynamic> ? json['error'] : null;
    throw ApiException.fromResponse(
      response.statusCode,
      error is Map<String, dynamic> ? error : null,
    );
  }
}
