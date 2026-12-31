#!/bin/bash
# Comprueba <sitio>, ya firmado, contra lo publicado y lo guarda en la rama «publicado» de origin.
#   tools/ci/guardar.sh <sitio> [llave pública]
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
sitio=$(cd "$1" && pwd)
publica=${2:-$raiz/llaves/aurx-ports.pub}
temporal=$(mktemp -d)
trap 'rm -rf "$temporal"' EXIT
estado=0
"$raiz/tools/ci/publicado.sh" "$temporal/publicado" || estado=$?
padre=()
case $estado in
0)
    python3 "$raiz/tools/comprobar.py" "$sitio" --publica "$publica" --anterior "$temporal/publicado"
    padre=(-p "$(git rev-parse FETCH_HEAD)")
    ;;
4) python3 "$raiz/tools/comprobar.py" "$sitio" --publica "$publica" ;;
*) exit 1 ;;
esac
# Un commit solo con esa carpeta, sin tocar la copia de trabajo.
export GIT_INDEX_FILE="$temporal/indice" GIT_WORK_TREE="$sitio"
GIT_DIR=$(git rev-parse --absolute-git-dir)
export GIT_DIR
cd "$sitio"
git -c core.autocrlf=false add --force --all .
serial=$(python3 -c 'import json; print(json.load(open("index.json", encoding="utf-8"))["serial"])')
commit=$(git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit-tree "$(git write-tree)" "${padre[@]}" -m "Publicar el índice $serial")
# Sin forzar: si otra publicación se adelantó, falla.
git push --quiet origin "$commit:refs/heads/publicado"
echo "Publicado el índice $serial"
