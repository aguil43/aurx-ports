#!/bin/bash
# Firma <sitio> con la llave de AURX_LLAVE (PEM cifrado) y AURX_CLAVE, y lo comprueba entero.
#   tools/ci/firmar.sh <sitio> [llave pública]
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
publica=${2:-$raiz/llaves/aurx-ports.pub}
: "${AURX_LLAVE:?falta el secreto AURX_LLAVE}" "${AURX_CLAVE:?falta el secreto AURX_CLAVE}"
umask 077
temporal=$(mktemp -d)
trap 'rm -rf "$temporal"' EXIT
printf '%s\n' "$AURX_LLAVE" > "$temporal/llave.pem"
unset AURX_LLAVE
python3 "$raiz/tools/firmar.py" "$1/index.json" --llave "$temporal/llave.pem" --publica "$publica"
