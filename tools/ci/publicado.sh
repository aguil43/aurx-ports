#!/bin/bash
# Deja en <carpeta> lo que se sirve ahora, la rama «publicado» de origin, y sale con 0. Si la rama no existe
# sale con 4; cualquier otro fallo (la red, por ejemplo) es un error, para no tomarlo por un repositorio nuevo.
#   tools/ci/publicado.sh <carpeta>
set -euo pipefail
estado=0
git ls-remote --exit-code --heads origin refs/heads/publicado > /dev/null || estado=$?
[ "$estado" -ne 2 ] || exit 4
[ "$estado" -eq 0 ] || { echo "publicado: no se pudo consultar origin" >&2; exit 1; }
git fetch --quiet --depth 1 origin refs/heads/publicado
mkdir "$1"
git archive FETCH_HEAD | tar -x -C "$1"
