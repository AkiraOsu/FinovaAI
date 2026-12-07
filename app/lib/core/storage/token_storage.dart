import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guarda el refresh token en el almacenamiento seguro del sistema
/// (Keychain en iOS, Keystore en Android). El access token vive solo en
/// memoria.
class TokenStorage {
  new([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _refreshKey = 'finova.refresh_token';
  static const _themeKey = 'finova.theme_mode';

  Future<String?> readRefreshToken() => _storage.read(key: _refreshKey);

  Future<void> writeRefreshToken(String token) =>
      _storage.write(key: _refreshKey, value: token);

  Future<void> clear() => _storage.delete(key: _refreshKey);

  Future<String?> readThemeMode() => _storage.read(key: _themeKey);

  Future<void> writeThemeMode(String mode) =>
      _storage.write(key: _themeKey, value: mode);
}
