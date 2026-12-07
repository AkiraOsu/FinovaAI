# FINOVA AI

App para PyMEs mexicanas: cobra con QR CoDi, registra cada venta y pregúntale a un asistente cómo va el negocio.

```
Comerciante → monto → QR CoDi → cliente paga → FINOVA confirma → venta registrada
```

| Carpeta | Contenido |
|---|---|
| `backend/` | API REST en Node.js 22+ con Fastify, TypeScript y PostgreSQL |
| `app/` | App Flutter para iOS y Android (Riverpod, GoRouter, Material 3) |
| `docs/` | [Arquitectura](docs/ARCHITECTURE.md), [integración Pey](docs/PEY.md), [sistema de diseño](docs/DESIGN_SYSTEM.md) |

## Estado de los pagos

El backend arranca en **modo SIMULACIÓN**. En ese modo ningún cobro mueve dinero, el QR no es un CoDi válido y la app muestra la franja "SIMULACIÓN" en cada pantalla. Para cobros reales con Pey sigue [docs/PEY.md](docs/PEY.md#para-activar-cobros-reales).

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

Compilar para iOS requiere macOS con Xcode. Corre `flutter pub get` en `app/`, abre `app/ios/Runner.xcworkspace`, elige el esquema `production` y tu equipo de firma, y ejecuta. GitHub Actions compila iOS sin firma en cada push para detectar errores.

### Android

GitHub Actions genera un APK de depuración del sabor `production` en cada push (pestaña Actions → artefacto `finova-android-debug`). Define el secreto `API_BASE_URL` del repositorio para que el APK apunte a tu backend.

## Seguridad

- Las llaves de Pey y Anthropic viven solo en variables de entorno del backend. `.env` está en `.gitignore`.
- Contraseñas con scrypt. Access token de 15 minutos en memoria, refresh token rotativo en Keychain/Keystore.
- Cada consulta filtra por el negocio del usuario autenticado.
- Webhooks de Pey verificados con firma Standard Webhooks y deduplicados.
- Cobros idempotentes y pagos únicos por transacción del proveedor.
- Logs sin tokens, contraseñas ni firmas.
