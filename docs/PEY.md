# Integración con Pey (CoDi)

Esta integración usa solo lo que publica la documentación de Pey. Nada de lo que sigue es una suposición: cada punto cita su fuente.

## Lo que dice la documentación

| Tema | Dato | Fuente |
|---|---|---|
| URL de la API | `https://api.pey.mx`. El ambiente de pruebas aparece como "próximamente". | [docs.pey.mx/openapi.json](https://docs.pey.mx/openapi.json) |
| Autenticación | `Authorization: Bearer <API key>`. La key se crea en portal.pey.mx → Desarrollador. | [docs.pey.mx](https://docs.pey.mx/) |
| Crear QR | `POST /codi/qr` con `amount` (MXN), `concept` (≤40), `expiration` (0 o ≥360 s), `numRef` (1 a 7 dígitos), `metadata`. Responde `201 {id, qrString, qrImage}`. | [Create QR](https://docs.pey.mx/en/docs/api/create-qr/) |
| Consultar pagos | `GET /transaction/codi/qr/{id}` devuelve `{items[], nextToken}`, 20 por página. Estados `PENDING` y `PAID`. | [Get CoDi QR transactions](https://docs.pey.mx/en/docs/api/get-co-di-qr-transactions/) |
| Webhook | Evento `codi.qr.payment_received` con `codiQrId`, `transactionId`, `amount`, `datePaid`, `metadata`. Firmado con Standard Webhooks (`webhook-id`, `webhook-timestamp`, `webhook-signature`, secreto `whsec_…`). | [Webhook CoDi QR](https://docs.pey.mx/en/docs/webhooks/codi/qr/) |
| Errores | `{"error": {"message", "type", "requestId"}}`. 400: `INVALID_REQUEST`, `PEY_CONSISTENCY_ERROR`, `INVALID_STATE`, `INVALID_AMOUNT`, `INVALID_PARAMETER`. 429: `CALL_LIMIT_REACHED`. 503: `SERVICE_UNAVAILABLE`, `FLAGS_UNAVAILABLE`. | openapi.json |
| Versión | Cabecera de versión de API `2026-10-20`. | openapi.json |
| Webhooks por key | Un webhook por API key. El secreto se puede rotar. | [docs.pey.mx](https://docs.pey.mx/) |
| Otros eventos | `payment_link.status_updated` y `bank.account.updated`. FINOVA los responde con 200 y no los procesa. | [docs.pey.mx](https://docs.pey.mx/) |
| Pagos repetidos | Un QR acepta más de un pago hasta que vence. | Create QR |
| CLABE | El registro de una CLABE para CoDi ante Banxico tarda 5 días hábiles. | [Crear una API key](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/) |
| Cuenta de pruebas | Pey publica una CLABE que se activa de inmediato y recibe pagos reales. Esos pagos no se devuelven. | [Crear una API key](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/) |

La documentación no describe:

- un endpoint para cancelar un QR, ni estados de fallo, cancelación o reembolso (solo `PENDING` y `PAID`);
- una cabecera de idempotencia;
- la política de reintentos ni el tiempo de espera del webhook.

FINOVA no supone ninguno de esos comportamientos.

## Cómo lo usa FINOVA

1. La app envía monto y concepto al backend con una `Idempotency-Key`.
2. El backend crea el cobro en su base de datos y llama `POST /codi/qr` con `metadata.chargeId`.
3. La app muestra el `qrString` como QR y consulta el estado cada 2 s.
4. Pey llama al webhook `POST /v1/webhooks/pey`. El backend verifica la firma y descarta eventos repetidos por `webhook-id`.
5. El pago se registra una sola vez por `transactionId` (restricción única en la tabla `payments`).
6. Si el webhook no llega, el backend consulta `GET /transaction/codi/qr/{id}` cada 5 s mientras la app tiene abierto el cobro. Además, al arrancar y cada 2 minutos revisa los cobros reales pendientes y los vencidos o cancelados sin pago de las últimas 72 horas.

Casos especiales:

- Un pago con monto distinto queda marcado `amount_mismatch`. Si es menor, el cobro sigue pendiente con motivo `partial_payment`.
- Cancelar en FINOVA no anula el QR en Pey. Si el cliente paga antes del vencimiento, el pago se registra con la marca `paid_after_cancel`.
- Al vencer el QR, el cobro pasa a `CANCELLED` con motivo `expired`.
- Un segundo pago al mismo QR ya pagado se registra con la marca `extra_payment`, sin duplicar la venta original.
- Una firma inválida responde 401 y solo se anota en el log del servidor, sin el cuerpo. No escribe en la base de datos, para que nadie pueda llenarla.

## Controles financieros

- La app no tiene ninguna ruta que marque un cobro como pagado. `POST /v1/charges` rechaza campos extra (`.strict()`), y `PUT`/`PATCH` sobre un cobro responden 404.
- `SUCCEEDED` solo lo escribe el backend al registrar un pago verificado (webhook firmado o consulta a Pey).
- Cada cobro creado, cancelado, vencido o pagado deja una fila en `audit_log`. La tabla tiene una regla que ignora `UPDATE`.
- `GET /v1/charges/:id/audit` y `GET /v1/audit` muestran esa bitácora solo al negocio dueño.

## Para activar cobros reales

Guía paso a paso: [ACTIVAR_PEY.md](ACTIVAR_PEY.md).

Hace falta lo siguiente. Nada de esto está en el repositorio.

1. Cuenta de Pey con una cuenta de pago `codi` activa: la tuya (5 días hábiles de registro ante Banxico) o la de pruebas de Pey (inmediata).
2. API key de portal.pey.mx → Desarrollador.
3. Backend desplegado con URL pública HTTPS y PostgreSQL. `render.yaml` en la raíz despliega `backend/Dockerfile` en Render y crea la base.
4. Webhook registrado en portal.pey.mx apuntando a `https://<tu-backend>/v1/webhooks/pey`, y su secreto `whsec_…`.
5. Variables del backend: `PAYMENTS_MODE=pey`, `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `DATABASE_URL`, `JWT_SECRET`, `PUBLIC_BASE_URL`, `CORS_ORIGINS`. En Render, `PUBLIC_BASE_URL` sale de `RENDER_EXTERNAL_URL`. Con `NODE_ENV=production` y `PAYMENTS_MODE=pey` el servidor no arranca sin `DATABASE_URL` ni con un `PUBLIC_BASE_URL` que no sea HTTPS.

Pey indica que las pruebas se hacen en producción con montos de $0.01. Usa solo tu propia cuenta bancaria para pagar.

## Modo SIMULACIÓN

Con `PAYMENTS_MODE=simulation` el backend no contacta a Pey:

- El QR contiene `FINOVA-SIMULACION|NO-ES-UN-COBRO-REAL|…`, que ningún banco acepta.
- El botón "Simular pago del cliente" genera un evento con la forma de `codi.qr.payment_received`, lo firma con un secreto aleatorio creado al arrancar y lo procesa con el mismo código del webhook real.
- Cobros y pagos se guardan con `is_simulated = true`. La app muestra la franja "SIMULACIÓN" en cada pantalla y en el comprobante.
- El endpoint público del webhook no existe en este modo.

## Cumplimiento

FINOVA no afirma cumplir ninguna regulación. Pey es quien opera CoDi con Banxico. Antes de cobrar a clientes reales conviene revisar con Pey y con un asesor legal los requisitos aplicables (KYC del comercio, aviso de privacidad, facturación).
