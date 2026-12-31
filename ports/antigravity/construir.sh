#!/usr/bin/env bash
# Pone en src/ el curl con el que se descarga Antigravity CLI. Antigravity no está aquí: es de Google y lo descarga
# quien lo usa, con «agy». Necesita lo mismo que tools/curl.sh.
set -euo pipefail

PORT=$(cd "$(dirname "$0")" && pwd)
RAIZ=$(cd "$PORT/../.." && pwd)
"$RAIZ/tools/curl.sh" | tail -1
rm -rf "$PORT/src"
mkdir -p "$PORT/src/lib" "$PORT/src/licencias"
cp "$RAIZ/salida/curl-android/curl" "$PORT/src/lib/curl"
cp "$RAIZ"/salida/curl-android/licencias/* "$PORT/src/licencias/"
find "$PORT/src" -type f -exec chmod 644 {} +
cd "$PORT"
find src -type f | sort | xargs sha256sum > SHA256SUMS
