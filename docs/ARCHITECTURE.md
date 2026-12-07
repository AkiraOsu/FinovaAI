# Arquitectura de FINOVA AI

```
App Flutter (iOS, Android, web)
  │  HTTPS + JWT (access 15 min en memoria, refresh 30 días en Keychain/Keystore)
  ▼
Backend Node.js (Fastify + TypeScript)
  ├── PostgreSQL / Supabase  (PGlite embebido en desarrollo)
  ├── Pey API                (QR CoDi, consulta de pagos)  ◄── webhook firmado
  └── Claude API             (asistente, herramientas sobre la base de datos)
```

La app no guarda llaves de Pey ni de Anthropic. Solo conoce la URL del backend.

## Backend (`backend/`)

| Carpeta | Contenido |
|---|---|
| `src/config` | Variables de entorno validadas con zod. El servidor no arranca si falta una variable obligatoria. |
| `src/db` | Cliente Postgres o PGlite y migraciones SQL versionadas. |
| `src/modules/auth` | Registro, login, refresh con rotación (revoca todo si se reutiliza un token), recuperación de contraseña. Contraseñas con scrypt. |
| `src/modules/business` | Datos del negocio. Cada usuario tiene un negocio. |
| `src/modules/charges` | Cobros: creación idempotente, consulta con conciliación, cancelación, historial con filtros, registro de pagos. |
| `src/modules/payments` | Proveedores: `PeyProvider` (API real) y `SimulatedProvider`. |
| `src/modules/webhooks` | Verificación Standard Webhooks y deduplicación en `webhook_events`. |
| `src/modules/stats` | Totales, series por día, hora, día de la semana y concepto, en hora de la Ciudad de México. Solo cuentan pagos confirmados. |
| `src/modules/assistant` | Claude con herramientas que consultan estadísticas del negocio autenticado. Asistente básico por reglas si no hay credenciales. |
| `src/modules/audit` | `AuditService`: bitácora `audit_log` de cobros, pagos, webhooks rechazados, metas y propuestas. La tabla ignora `UPDATE`. |
| `src/modules/smartflow` | Parser de instrucciones ("Cobra 185 pesos por dos cafés y un sándwich") y propuestas de cobro o meta. |
| `src/modules/goals` | Metas por día, semana (lunes a domingo) o mes, en hora de la Ciudad de México. |
| `src/modules/insights` | Business Pulse: resumen del día contra el mismo día de la semana pasada y recomendaciones con evidencia. |
| `src/routes` | Rutas HTTP. Todas las consultas filtran por el negocio del usuario del token. |

### Garantías del flujo de cobro

- Monto validado en el backend: entero en centavos, de 1 a 10,000,000.
- `Idempotency-Key` por negocio: un reintento devuelve el mismo cobro.
- El estado `SUCCEEDED` solo lo pone el backend al registrar un pago del proveedor. La app no puede marcar un cobro como pagado.
- `UNIQUE(provider, provider_transaction_id)` en `payments` impide registrar dos veces una transacción.
- `UNIQUE(provider, event_id)` en `webhook_events` descarta webhooks repetidos.
- Firma de webhook inválida responde 401 y no toca la base de datos.

### Asistente

- Modelo `claude-opus-5-5` con razonamiento adaptativo y `effort` configurable.
- Herramientas: resumen por periodo, comparación, ventas diarias, mejores días, horas, días de la semana, conceptos, últimos cobros y `show_chart`.
- `show_chart` recibe métrica y periodo. El servidor calcula los valores, así el modelo no puede inventar cifras en una gráfica.
- Con el beta `server-side-fallback-2026-07-01` y `fallbacks: "default"`, si el modelo declina por política la API reintenta con el modelo de respaldo.
- Sin `ANTHROPIC_API_KEY` ni sesión de `ant auth login`, responde el asistente por reglas con los mismos datos.
- Herramientas nuevas: `get_business_pulse`, `get_goals`, `propose_charge` y `propose_goal`.

### FINOVA AI SmartFlow

1. El comerciante escribe o dicta (micrófono del teclado) una instrucción.
2. `POST /v1/smartflow/interpret` o el asistente devuelven una propuesta con monto, concepto y desglose. No se crea ningún cobro.
3. Si el modelo propone un precio o total que no aparece en el mensaje, el backend descarta la propuesta.
4. Si el total dicho no coincide con la suma de los artículos, la respuesta pide aclarar el monto.
5. La app muestra la hoja "Confirma el cobro". Solo al confirmar llama `POST /v1/charges` con `source: "smartflow"`.
6. El `id` de la propuesta es la `Idempotency-Key`: confirmar dos veces devuelve el mismo cobro.

### Metas e insights

- Una meta cuenta solo pagos confirmados. Los cobros pendientes se muestran aparte y no suman al avance.
- Las recomendaciones de ritmo piden al menos 7 días con ventas en las últimas 4 semanas.
- Cada insight trae `evidence` con los números que lo sustentan. Con pocos datos, `needsMoreData` dice qué falta (por ejemplo, 30 ventas en 30 días para la hora pico).

### Endpoints

| Ruta | Uso |
|---|---|
| `GET /v1/insights/pulse` | Business Pulse del día con metas e insights |
| `GET/PUT /v1/goals`, `DELETE /v1/goals/:period` | Metas de ventas |
| `POST /v1/smartflow/interpret` | Interpreta una instrucción de cobro o meta |
| `GET /v1/charges/concepts` | Conceptos recientes para chips rápidos |
| `GET /v1/charges/:id/audit`, `GET /v1/audit` | Bitácora del negocio |

## App (`app/`)

| Carpeta | Contenido |
|---|---|
| `lib/core` | Configuración (`API_BASE_URL`), cliente HTTP con renovación de sesión, almacenamiento seguro, formatos MXN. |
| `lib/data` | Modelos y repositorios por dominio. |
| `lib/state` | Providers de Riverpod: sesión, tema, datos de pantallas. |
| `lib/router` | GoRouter con redirecciones según el estado de sesión. |
| `lib/design` | Tokens, temas claro (Fusion) y oscuro (Midnight), componentes. |
| `lib/features` | Pantallas: acceso, dashboard (con Metas y Business Pulse), cobro (monto, confirmación, QR, éxito), metas, historial, estadísticas, asistente con tarjetas de propuesta, perfil. |

Navegación inferior: Inicio, Actividad, Cobrar (central) y Asistente. El perfil se abre desde el avatar y las estadísticas desde el ícono del dashboard.
