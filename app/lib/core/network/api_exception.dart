/// Error devuelto por el backend con un código estable y un mensaje en
/// español listo para mostrarse: qué pasó y qué puede hacer el comerciante.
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
          'No hay conexión con FINOVA. Revisa tu internet e intenta de nuevo. '
          'Si tu internet funciona, espera un minuto: el servidor puede estar '
          'arrancando.';

  /// El backend no respondió a tiempo.
  const new timeout()
    : statusCode = 0,
      code = 'TIMEOUT',
      message =
          'FINOVA tardó demasiado en responder. El servidor puede estar '
          'arrancando: espera un minuto e intenta de nuevo.';

  /// Respuesta de error del backend. `error` es el objeto `error` del JSON;
  /// llega nulo cuando responde el proxy del hosting y no el backend.
  factory fromResponse(int status, Map<String, dynamic>? error) {
    if (error == null) {
      return switch (status) {
        502 || 503 || 504 => ApiException(
          statusCode: status,
          code: 'SERVER_STARTING',
          message:
              'El servidor de FINOVA está arrancando. Espera un minuto e '
              'intenta de nuevo.',
        ),
        _ => ApiException(
          statusCode: status,
          code: 'HTTP_$status',
          message:
              'FINOVA tuvo un problema ($status). Intenta de nuevo en un '
              'momento.',
        ),
      };
    }
    final code = error['code'] as String? ?? 'ERROR';
    final message = error['message'] as String?;
    return ApiException(
      statusCode: status,
      code: code,
      message: switch (code) {
        'PAYMENT_PROVIDER_ERROR' => _providerMessage(error['details']),
        _ => message ?? 'Ocurrió un error. Intenta de nuevo.',
      },
    );
  }

  final int statusCode;
  final String code;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  /// No se sabe si la solicitud llegó: no hubo respuesta del backend.
  bool get isConnection => code == 'NETWORK_ERROR' || code == 'TIMEOUT';

  /// Puede resolverse solo al repetir la solicitud.
  bool get isTransient =>
      isConnection || statusCode == 429 || statusCode >= 500;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Errores de Pey. El backend manda el tipo documentado por Pey en
/// `details.type` y el estado HTTP en `details.status`.
String _providerMessage(Object? details) {
  final d = details is Map<String, dynamic>
      ? details
      : const <String, dynamic>{};
  return switch (d['type']) {
    'INVALID_STATE' =>
      'Tu cuenta CoDi todavía no está activa en Pey y no se generó el QR. '
          'Revisa tu cuenta en portal.pey.mx: el registro de la CLABE tarda '
          'hasta 5 días hábiles.',
    'CALL_LIMIT_REACHED' =>
      'Pey llegó a su límite de solicitudes y no generó el QR. Espera unos '
          'minutos e intenta de nuevo.',
    'SERVICE_UNAVAILABLE' || 'FLAGS_UNAVAILABLE' =>
      'CoDi no está disponible en este momento y no se generó el QR. Intenta '
          'en unos minutos o cobra de otra forma.',
    'INVALID_AMOUNT' =>
      'Pey no aceptó ese monto y no se generó el QR. Cambia el monto e '
          'intenta de nuevo.',
    _ => switch (d['status']) {
      401 || 403 =>
        'Pey no aceptó la conexión de FINOVA y no se generó el QR. Avisa a '
            'quien administra FINOVA en tu negocio.',
      null =>
        'FINOVA no pudo comunicarse con Pey y no hay QR para cobrar. Intenta '
            'de nuevo en un momento.',
      _ =>
        'Pey tuvo un problema y no se generó el QR. Intenta de nuevo en unos '
            'minutos.',
    },
  };
}
