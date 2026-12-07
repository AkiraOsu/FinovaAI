import 'package:flutter/foundation.dart';

/// Configuración de compilación. La URL del backend se define con
/// `--dart-define=API_BASE_URL=https://api.tu-dominio.mx`.
///
/// La app nunca guarda credenciales de Pey ni de Anthropic: solo habla con el
/// backend de FINOVA, que es quien tiene esas llaves.
abstract final class AppConfig {
  static const _fromEnv = String.fromEnvironment('API_BASE_URL');

  /// URL base del backend.
  static String get apiBaseUrl {
    if (_fromEnv.isNotEmpty) return _fromEnv;
    // El emulador de Android llega a la computadora anfitriona por 10.0.2.2.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  /// Cada cuánto la pantalla del QR consulta el estado del cobro.
  static const chargePollInterval = Duration(seconds: 2);
}
