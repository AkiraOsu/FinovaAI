# FINOVA AI

App para PyMEs mexicanas: cobra con QR CoDi, registra cada venta y pregúntale a un asistente cómo va el negocio.

```
Comerciante → monto → QR CoDi → cliente paga → FINOVA confirma → venta registrada
```

| Carpeta | Contenido |
|---|---|
| `backend/` | API REST en Node.js 22+ con Fastify, TypeScript y PostgreSQL |
| `app/` | App Flutter para iOS y Android (Riverpod, GoRouter, Material 3) |
| `docs/` | [Arquitectura](docs/ARCHITECTURE.md), [integración Pey](docs/PEY.md), [activar cobros reales](docs/ACTIVAR_PEY.md), [sistema de diseño](docs/DESIGN_SYSTEM.md), [entrega del hackatón](docs/entrega/lista-final.md) |

## Estado de los pagos

El servidor publicado en <https://finova-backend-ze05.onrender.com> cobra con CoDi real a través de Pey desde el 14 de diciembre de 2026. Su `/v1/config` responde `"isSimulation":false`. Solo cobran las cuentas que aparecen en `REAL_CHARGES_EMAILS`. Los pasos para activarlo están en [docs/ACTIVAR_PEY.md](docs/ACTIVAR_PEY.md).

Una copia local arranca en **modo SIMULACIÓN**. En ese modo ningún cobro mueve dinero, el QR no es un CoDi válido y la app muestra la franja "SIMULACIÓN" en cada pantalla.

## Correr el backend

Requiere Node.js 22 o mayor.

```bash
cd backend
npm install
cp .env.example .env        # en Windows: copy .env.example .env
# Edita JWT_SECRET en .env (mínimo 32 caracteres)
npm run dev                 # http://localhost:8080
```

Sin `DATABASE_URL` usa PGlite (PostgreSQL embebido) en `backend/data/`. Con Supabase, pega la cadena de conexión en `DATABASE_URL` y corre `npm run migrate`.

Pruebas:

```bash
npm run typecheck
npm test
```

### Asistente con Claude

Sin credenciales, el asistente responde con un motor de reglas sobre los mismos datos. Para usar Claude en tu máquina:

```bash
ant auth login        # o define ANTHROPIC_API_KEY en backend/.env
```

En un servidor desplegado usa `ANTHROPIC_API_KEY`.

## Demo web

El backend sirve la versión web de la app en <https://finova-backend-ze05.onrender.com>. Después de cambiar `app/`, vuelve a compilarla y haz commit de `backend/public`:

```bash
bash scripts/build-web.sh
```

## Correr la app

Requiere Flutter 3.50 o mayor.

```bash
cd app
flutter pub get
flutter run -d chrome -t lib/main_development.dart               # web, backend en localhost:8080
flutter run --flavor development -t lib/main_development.dart   # emulador Android: usa 10.0.2.2:8080
flutter run --flavor production -t lib/main_production.dart \
  --dart-define=API_BASE_URL=https://api.tu-dominio.mx          # teléfono real
```

La app tiene tres sabores (`development`, `staging`, `production`) con nombre e identificador propios. Detalle en [app/README.md](app/README.md).

Un teléfono físico no ve `localhost`. Usa la IP de tu computadora en la red local (`http://192.168.x.x:8080`) o el backend desplegado con HTTPS.

### iPhone

Compilar para iOS requiere macOS con Xcode. Corre `flutter pub get` en `app/`, abre `app/ios/Runner.xcworkspace`, elige el esquema `production` y tu equipo de firma, y ejecuta. GitHub Actions compila iOS sin firma en cada push a `main` y en cada pull request para detectar errores.

### Android

GitHub Actions genera un APK de depuración del sabor `production` en cada push a `main` y en cada pull request (pestaña Actions → artefacto `finova-android-debug`). Define el secreto `API_BASE_URL` del repositorio para que el APK apunte a tu backend.

## Desplegar el backend

`render.yaml` crea en Render un servicio Docker desde `backend/Dockerfile` y una base PostgreSQL gratuita (`finova-db`). Render llena `DATABASE_URL` y genera `JWT_SECRET`. Los secretos (`PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `ANTHROPIC_API_KEY`) se capturan en el panel de Render y nunca se guardan en el repositorio. La base gratuita vence [30 días después de crearla](https://render.com/docs/free).

1. En Render: New → Blueprint → este repositorio. El servicio arranca en simulación, sin llaves de Pey.
2. Para cobrar de verdad, sigue [docs/ACTIVAR_PEY.md](docs/ACTIVAR_PEY.md).

`render.yaml` fija `PAYMENTS_MODE: simulation`. Al sincronizar el Blueprint, Render regresa a ese valor aunque lo hayas cambiado en el panel. Revisa `GET /v1/config` después de cada despliegue.

## Hackathon México

Las [reglas](https://hackatonmexico.com/reglas) piden un cobro CoDi generado con la API de Pey, funcionando en producción. Una integración simulada no cumple. Entregables, con cierre el 15 de diciembre de 2026 a las 23:59 (CDMX):

- liga pública de la demo, con credenciales de prueba si pide inicio de sesión;
- video de 3 minutos o menos con el cobro CoDi completo;
- descripción de 500 palabras o menos e instrucciones de prueba de 1,000 palabras o menos;
- declaración de componentes previos y de terceros;
- lista de integrantes.

## Seguridad

- Las llaves de Pey y Anthropic viven solo en variables de entorno del backend. `.env` está en `.gitignore`.
- Contraseñas con scrypt. Access token de 15 minutos en memoria, refresh token rotativo en Keychain/Keystore.
- Cada consulta filtra por el negocio del usuario autenticado.
- Webhooks de Pey verificados con firma Standard Webhooks y deduplicados.
- Cobros idempotentes y pagos únicos por transacción del proveedor.
- Logs sin tokens, contraseñas ni firmas.
- Bitácora `audit_log` de cada cobro y pago.
- SmartFlow solo propone: ningún cobro se genera sin que el comerciante lo confirme.
