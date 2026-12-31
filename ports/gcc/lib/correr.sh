#!/system/bin/sh
# Compila y ejecuta un programa. Android no deja ejecutar los de la carpeta personal, pero sí abrirlos con linker64.
uso() {
    cat >&2 <<'FIN'
Uso: correr <fuente.cpp | fuente.c | programa> [argumentos] [< entrada.txt]

  correr a.cpp < 1.txt    compila a.cpp en ./a, si cambió, y lo ejecuta
  correr ./a < 1.txt      solo ejecuta

Opciones de compilación: CXXFLAGS o CFLAGS; si no, -O2 -Wall. Para compilar de nuevo sin cambiar el código, borra ./a.
FIN
    exit 2
}

case ${1:-} in
'' | -h | --help) uso ;;
esac
fuente=$1
shift
if [ ! -f "$fuente" ]; then
    echo "correr: no existe $fuente" >&2
    exit 1
fi
case $fuente in
*.cpp | *.cc | *.cxx) compilador=g++ opciones=${CXXFLAGS:--O2 -Wall} ;;
*.c) compilador=gcc opciones=${CFLAGS:--O2 -Wall} ;;
*) compilador= ;;
esac
programa=$fuente
if [ -n "$compilador" ]; then
    programa=${fuente%.*}
    if [ ! -f "$programa" ] || [ "$fuente" -nt "$programa" ]; then
        # Las opciones son varias palabras.
        # shellcheck disable=SC2086
        $compilador $opciones -o "$programa" "$fuente" -lm < /dev/null || exit
    fi
fi
ruta=$(realpath "$programa") || exit
exec "${CORRER_CON:-/system/bin/linker64}" "$ruta" "$@"
