# «extraer» en un HOME temporal; lo lanza tools/probar.py con cada shell.
set -u
fallo() { echo "FALLO: $*" >&2; exit 1; }
cd "$HOME" || exit 1

mkdir "mis datos" && echo hola > "mis datos/a b.txt" || exit 1
tar -czf "./-raro.tar.gz" "mis datos"
tar -cf simple.tar "mis datos"

extraer simple.tar >/dev/null || fallo "tar"
[ "$(cat "simple/mis datos/a b.txt")" = hola ] || fallo "contenido del tar"
extraer -raro.tar.gz >/dev/null || fallo "nombre que empieza por guion"
[ -f "./-raro/mis datos/a b.txt" ] || fallo "contenido del tar.gz"

echo mio > simple/marca
extraer simple.tar 2>/dev/null && fallo "debía negarse a pisar la carpeta"
[ "$(cat simple/marca)" = mio ] || fallo "tocó una carpeta que ya existía"

for fin in tar tar.gz tgz tar.bz2 zip; do
    echo basura > "roto.$fin"
    extraer "roto.$fin" >/dev/null 2>&1 && fallo "un $fin dañado debía fallar"
    [ ! -e roto ] || fallo "dejó la carpeta de un $fin dañado"
done
extraer no-existe.tar 2>/dev/null && fallo "un archivo que no existe debía fallar"
echo x > texto.txt
extraer texto.txt 2>/dev/null && fallo "un formato desconocido debía fallar"
extraer 2>/dev/null
[ $? -eq 2 ] || fallo "sin argumentos debe salir con 2"
