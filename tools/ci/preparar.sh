#!/bin/bash
# Empaqueta lo que haya nuevo en <salida>. Escribe «cambios» y «servido» (true o false) en $GITHUB_OUTPUT.
#   tools/ci/preparar.sh <salida> <primera: true|false>
set -euo pipefail
herramientas=$(cd "$(dirname "$0")/.." && pwd)
temporal=$(mktemp -d)
trap 'rm -rf "$temporal"' EXIT
estado=0
"$herramientas/ci/publicado.sh" "$temporal/publicado" || estado=$?
case $estado in
0)
    servido=true
    [ "$2" != true ] || { echo "Ya hay algo publicado: no es la primera vez" >&2; exit 1; }
    origen=(--anterior "$temporal/publicado")
    ;;
4)
    servido=false
    if [ "$2" != true ]; then
        # Empezar de cero con el serial 1 se pide a mano: si la rama se borró por error, hay que recuperarla.
        echo "::warning::No existe la rama «publicado»; la primera publicación se lanza a mano con «primera»."
        printf 'cambios=false\nservido=false\n' >> "$GITHUB_OUTPUT"
        exit 0
    fi
    origen=(--nuevo)
    ;;
*) exit 1 ;;
esac
estado=0
python3 "$herramientas/empaquetar.py" --salida "$1" "${origen[@]}" || estado=$?
case $estado in
0) cambios=true ;;
3) cambios=false ;;
*) exit 1 ;;
esac
printf 'cambios=%s\nservido=%s\n' "$cambios" "$servido" >> "$GITHUB_OUTPUT"
