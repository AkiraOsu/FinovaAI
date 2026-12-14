#!/usr/bin/env bash
# Compila la versión web de la app y la copia a backend/public, de donde la
# sirve el backend. Después de correrlo hay que hacer commit de backend/public.
#
#   bash scripts/build-web.sh
#   API_BASE_URL=http://localhost:8097 bash scripts/build-web.sh   # prueba local
#
# Necesita Flutter (en el PATH o en la variable FLUTTER) y Node.
set -euo pipefail

API_BASE_URL="${API_BASE_URL:-https://finova-backend-ze05.onrender.com}"
FLUTTER="${FLUTTER:-flutter}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/app/build/web"
OUT="$ROOT/backend/public"

rm -rf "$BUILD"
cd "$ROOT/app"
# Una compilación release exige https: para probar en http://localhost se usa profile.
case "$API_BASE_URL" in https://*) MODE=--release ;; *) MODE=--profile ;; esac
# --no-web-resources-cdn: CanvasKit sale de nuestro servidor, no de gstatic.com.
"$FLUTTER" build web "$MODE" --no-web-resources-cdn --no-source-maps --no-wasm-dry-run \
  -t lib/main_production.dart \
  --dart-define=API_BASE_URL="$API_BASE_URL"

grep -qF "$API_BASE_URL" "$BUILD/main.dart.js" || { echo "main.dart.js no contiene $API_BASE_URL" >&2; exit 1; }

# Archivos que esta compilación (dart2js + CanvasKit) nunca pide.
cd "$BUILD"
rm -rf canvaskit/webparagraph
rm -f canvaskit/skwasm* canvaskit/wimp* .last_build_id flutter.js flutter_service_worker.js
find . \( -name '*.symbols' -o -name '*.map' \) -delete
sed -i '/^\/\/# sourceMappingURL=/d' flutter_bootstrap.js

# .gitattributes se conserva: mantiene la carpeta en git aunque esté vacía.
mkdir -p "$OUT"
find "$OUT" -mindepth 1 ! -path "$OUT/.gitattributes" -delete
cp -R . "$OUT/"

# Brotli al máximo, una sola vez aquí, para no gastar CPU del servidor.
cd "$OUT"
node - <<'JS'
const { readdirSync, readFileSync, statSync, writeFileSync } = require("node:fs");
const { brotliCompressSync, constants } = require("node:zlib");
const mb = (n) => `${(n / 1024 / 1024).toFixed(2)} MB`;
const files = readdirSync(".", { recursive: true }).filter((f) => statSync(f).isFile() && !f.endsWith(".gitattributes"));
let raw = 0;
let packed = 0;
for (const file of files) {
  const data = readFileSync(file);
  raw += data.length;
  if (data.length < 1024 || file.endsWith(".png")) continue;
  const br = brotliCompressSync(data, {
    params: { [constants.BROTLI_PARAM_QUALITY]: 11, [constants.BROTLI_PARAM_SIZE_HINT]: data.length },
  });
  writeFileSync(`${file}.br`, br);
  packed += br.length;
  if (data.length > 1024 * 1024) console.log(`${file}: ${mb(data.length)}, comprimido ${mb(br.length)}`);
}
console.log(`backend/public: ${files.length} archivos, ${mb(raw)}, más ${mb(packed)} de copias .br`);
JS
echo "Listo. API: $API_BASE_URL"
