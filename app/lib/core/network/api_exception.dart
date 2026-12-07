/// Error devuelto por el backend con un código estable y un mensaje en
/// español listo para mostrarse.
class ApiException implements Exception {
  const new({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  /// Error de red: no se pudo contactar al backend.
  const new network()
    : statusCode = 0,
      code = 'NETWORK_ERROR',
      message =
          'Sin conexión con FINOVA. Revisa tu internet e '
          'intenta de nuevo.';

  final int statusCode;
  final String code;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
