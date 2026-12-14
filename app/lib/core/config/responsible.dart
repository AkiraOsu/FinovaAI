/// Datos de la persona responsable de los datos personales, para el aviso de
/// privacidad. Los define el dueño de FINOVA AI: mientras digan "PENDIENTE"
/// el aviso se muestra así, a la vista.
abstract final class Responsible {
  static const pending = 'PENDIENTE';

  static const name = pending;
  static const email = pending;
  static const address = pending;

  /// Fecha de la última revisión del texto del aviso.
  static const updated = '14 de diciembre de 2026';

  static bool get isComplete =>
      name != pending && email != pending && address != pending;
}
