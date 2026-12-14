# FINOVA AI (app)

App Flutter para iOS y Android. Riverpod, GoRouter y Material 3 (`material_ui`).

Tres sabores comparten el mismo código y cambian el nombre y el identificador de la app:

| Sabor | Android e iOS | Nombre |
|---|---|---|
| production | `mx.finova.app` | FINOVA AI |
| staging | `mx.finova.app.stg` | [STG] FINOVA AI |
| development | `mx.finova.app.dev` | [DEV] FINOVA AI |

```bash
flutter pub get
flutter run --flavor development -t lib/main_development.dart
flutter run --flavor production -t lib/main_production.dart \
  --dart-define=API_BASE_URL=https://api.tu-dominio.mx
```

En desarrollo, sin `API_BASE_URL` la app usa `http://10.0.2.2:8080` en el emulador de Android y `http://localhost:8080` en lo demás. Una compilación `--release` sin una URL `https://` válida no abre: muestra el problema en pantalla. HTTP sin cifrar solo se permite en compilaciones de depuración de Android y hacia la red local en iOS.

Pruebas y análisis:

```bash
flutter analyze
flutter test
```

Estructura en [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md).
