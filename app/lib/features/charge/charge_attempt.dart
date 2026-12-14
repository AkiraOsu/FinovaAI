import 'package:uuid/uuid.dart';

/// Llave de idempotencia ligada a lo que se cobra. El mismo monto y concepto
/// conservan la llave: si la red falla y se reintenta, el backend devuelve el
/// mismo cobro. Si cambia algo, la llave cambia: con la anterior el backend
/// devolvería el cobro viejo, con el monto viejo.
class ChargeAttempt {
  (int, String)? _payload;
  String _key = '';

  String keyFor(int amountCents, String concept) {
    final payload = (amountCents, concept);
    if (payload != _payload) {
      _payload = payload;
      _key = const Uuid().v4();
    }
    return _key;
  }
}
