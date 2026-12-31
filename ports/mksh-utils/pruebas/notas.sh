# «notas» en un HOME temporal; lo lanza tools/probar.py con cada shell.
set -u
fallo() { echo "FALLO: $*" >&2; exit 1; }
igual() { [ "$1" = "$2" ] || fallo "se esperaba «$2» y salió «$1»"; }

igual "$(notas list)" "No hay notas."
igual "$(notas search nada)" "Sin coincidencias."
notas add uno dos || fallo "add"
notas add 'con * y \n' || fallo "add con símbolos"
igual "$(wc -l < "$HOME/notas.txt" | tr -d ' ')" 2
notas list | grep -q '^1:.*  uno dos$' || fallo "list"
notas search 'Y \N' | grep -q '^2:' || fallo "search no distingue mayúsculas ni usa patrones"

notas >/dev/null || fallo "sin argumentos lista"
notas add 2>/dev/null; igual $? 2
notas otra 2>/dev/null; igual $? 2

# Borrar solo la línea pedida, aunque falte el último salto.
printf '  uno \\n\r\ndos\t\ntres' > "$HOME/notas.txt"
cp "$HOME/notas.txt" "$HOME/antes"
for numero in 0 4 -1 x 1d 4294967297 ''; do
    notas del "$numero" 2>/dev/null && fallo "del «$numero» debía fallar"
    cmp -s "$HOME/notas.txt" "$HOME/antes" || fallo "del «$numero» cambió las notas"
done
notas del 2 >/dev/null || fallo "del 2"
printf '  uno \\n\r\ntres' | cmp -s - "$HOME/notas.txt" || fallo "del 2 no dejó las demás iguales"

# Si es un enlace, sigue siéndolo.
mv "$HOME/notas.txt" "$HOME/reales.txt"
ln -s reales.txt "$HOME/notas.txt"
notas del 1 >/dev/null || fallo "del por un enlace"
[ -L "$HOME/notas.txt" ] || fallo "el enlace desapareció"
igual "$(cat "$HOME/reales.txt")" tres
for resto in "$HOME"/*.txt.*; do [ ! -e "$resto" ] || fallo "queda $resto"; done

# La configuración decide el archivo.
echo 'NOTAS_ARCHIVO="$HOME/otras notas"' > "$HOME/.config/mksh-utils/config"
notas add aparte && [ -s "$HOME/otras notas" ] || fallo "no usa la configuración"
