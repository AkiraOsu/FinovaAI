import 'dart:async';
import 'dart:convert';

import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/storage/token_storage.dart';
import 'package:http/http.dart' as http;

/// Cliente HTTP del backend de FINOVA.
///
/// - Agrega el access token a cada solicitud.
/// - Si el backend responde 401, renueva la sesión una sola vez con el
///   refresh token y repite la solicitud.
/// - Convierte los errores del backend en [ApiException].
class ApiClient {
  new({required this.baseUrl, required this.storage, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final String baseUrl;
  final TokenStorage storage;
  final http.Client _http;

  String? _accessToken;
  Future<bool>? _refreshing;

  /// Se llama cuando la sesión ya no se puede renovar.
  void Function()? onSessionExpired;

  /// Se llama cuando el backend emite una sesión nueva.
  void Function(Map<String, dynamic> session)? onSession;

  /// Un servidor gratuito de Render tarda 50 s o más en despertar.
  static const _timeout = Duration(seconds: 75);

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String?>? query,
  }) => _send('GET', path, query: query);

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

  Future<bool> _doRefresh() async {
    final refresh = await storage.readRefreshToken();
    if (refresh == null) return false;
    try {
      final session = await _send(
        'POST',
        '/v1/auth/refresh',
        body: {'refreshToken': refresh},
        retryOnUnauthorized: false,
      );
      await saveSession(session);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await storage.clear();
        _accessToken = null;
      }
      if (e.code == 'NETWORK_ERROR') rethrow;
      return false;
    }
  }

  /// Guarda la sesión emitida por login, registro o renovación.
  Future<void> saveSession(Map<String, dynamic> session) async {
    _accessToken = session['accessToken'] as String?;
    final refresh = session['refreshToken'] as String?;
    if (refresh != null) await storage.writeRefreshToken(refresh);
    onSession?.call(session);
  }

  Future<void> clearSession() async {
    _accessToken = null;
    await storage.clear();
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String?>? query,
    Map<String, String>? headers,
    bool retryOnUnauthorized = true,
  }) async {
    final cleanQuery = <String, String>{
      for (final e in (query ?? const <String, String?>{}).entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    final uri = Uri.parse('$baseUrl$path')
        .replace(queryParameters: cleanQuery.isEmpty ? null : cleanQuery);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/json',
        if (body != null) 'Content-Type': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
        ...?headers,
      });
    if (body != null) request.body = jsonEncode(body);

    http.Response response;
    try {
      final streamed = await _http.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } on Exception {
      throw const ApiException.network();
    }

    if (response.statusCode == 401 &&
        retryOnUnauthorized &&
        !path.startsWith('/v1/auth/')) {
      final renewed = await refreshSession();
      if (renewed) {
        return await _send(
          method,
          path,
          body: body,
          query: query,
          headers: headers,
          retryOnUnauthorized: false,
        );
      }
      onSessionExpired?.call();
    }
    return _decode(response);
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
      return json is Map<String, dynamic> ? json : <String, dynamic>{};
    }
    final error = json is Map<String, dynamic> ? json['error'] : null;
    if (error is Map<String, dynamic>) {
      throw ApiException(
        statusCode: response.statusCode,
        code: error['code'] as String? ?? 'ERROR',
        message: error['message'] as String? ?? 'Ocurrió un error',
      );
    }
    throw ApiException(
      statusCode: response.statusCode,
      code: 'HTTP_${response.statusCode}',
      message: 'Ocurrió un error (${response.statusCode}). Intenta de nuevo.',
    );
  }
}
