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

## App (`app/`)

| Carpeta | Contenido |
|---|---|
| `lib/core` | Configuración (`API_BASE_URL`), cliente HTTP con renovación de sesión, almacenamiento seguro, formatos MXN. |
| `lib/data` | Modelos y repositorios por dominio. |
| `lib/state` | Providers de Riverpod: sesión, tema, datos de pantallas. |
| `lib/router` | GoRouter con redirecciones según el estado de sesión. |
| `lib/design` | Tokens, temas claro (Fusion) y oscuro (Midnight), componentes. |
| `lib/features` | Pantallas: acceso, dashboard, cobro (monto, QR, éxito), historial, estadísticas, asistente, perfil. |

Navegación inferior: Inicio, Actividad, Cobrar (central) y Asistente. El perfil se abre desde el avatar y las estadísticas desde el ícono del dashboard.
