import 'package:flutter/foundation.dart';

/// Configuración de compilación. La URL del backend se define con
/// `--dart-define=API_BASE_URL=https://api.tu-dominio.mx`.
///
/// La app nunca guarda credenciales de Pey ni de Anthropic: solo habla con el
/// backend de FINOVA, que es quien tiene esas llaves.
abstract final class AppConfig {
  static const _fromEnv = String.fromEnvironment('API_BASE_URL');

  /// URL base del backend. Solo se usa si [problem] es nulo.
  static String get apiBaseUrl =>
      resolveBaseUrl(_fromEnv, isWeb: kIsWeb, platform: defaultTargetPlatform);

  /// Motivo por el que esta compilación no puede funcionar, o nulo.
  static String? get problem => configProblem(_fromEnv, release: kReleaseMode);

  /// Cada cuánto la pantalla del QR consulta el estado del cobro.
  static const chargePollInterval = Duration(seconds: 2);
}

@visibleForTesting
String resolveBaseUrl(
  String fromEnv, {
  required bool isWeb,
  required TargetPlatform platform,
}) {
  // "https://servidor/" + "/v1/…" daría una ruta con doble diagonal.
  final url = fromEnv.trim().replaceFirst(RegExp(r'/+$'), '');
  if (url.isNotEmpty) return url;
  // El emulador de Android llega a la computadora anfitriona por 10.0.2.2.
  if (!isWeb && platform == TargetPlatform.android) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://localhost:8080';
}

/// Una versión publicada necesita la dirección HTTPS de su servidor. Sin ella
/// usaría la computadora de desarrollo y parecería una falla de internet.
@visibleForTesting
String? configProblem(String fromEnv, {required bool release}) {
  if (!release) return null;
  final url = fromEnv.trim();
  if (url.isEmpty) {
    return 'Esta versión se compiló sin la dirección del servidor '
        '(API_BASE_URL).';
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return 'La dirección del servidor (API_BASE_URL) de esta versión no es '
        'una URL https válida.';
  }
  return null;
}
