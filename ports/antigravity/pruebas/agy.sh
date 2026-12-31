# El script, con un linker64 y un servidor falsos: nada sale a la red. Los programas de ARM se prueban con qemu.
fallo() { echo "$*" >&2; exit 1; }
es() { # descripción esperado obtenido
    [ "$2" = "$3" ] || fallo "$1: esperaba «$2» y dio «$3»"
}
mkdir -p "$HOME/bin" servidor
export AURX_LINKER=$HOME/bin/linker PATH="$HOME/bin:$PATH"
base=$HOME/.local/share/antigravity
bajadas=$base/descargado
cat > bin/linker <<'FIN'
#!/bin/sh
programa=$1
shift
case $programa in
*/lib/curl)
    destino=/dev/stdout
    while [ $# -gt 1 ]; do
        [ "$1" = -o ] && destino=$2
        shift
    done
    [ -f "$HOME/servidor/${1##*/}" ] || exit 22
    if [ "$destino" = /dev/stdout ]; then cat "$HOME/servidor/${1##*/}"; else cp "$HOME/servidor/${1##*/}" "$destino"; fi
    ;;
*/antigravity) echo "$programa $*|$AGY_CLI_DISABLE_AUTO_UPDATE" ;;
esac
FIN
chmod 755 bin/linker
publicar() { # versión [dirección]: la pone en el servidor
    echo "programa $1" > antigravity
    tar czf servidor/cli.tar.gz antigravity
    url=${2:-https://storage.googleapis.com/antigravity-public}
    set -- "$1" $(sha512sum servidor/cli.tar.gz)
    printf '{\n  "version": "%s",\n  "url": "%s/%s/cli.tar.gz",\n  "sha512": "%s"\n}\n' "$1" "$url" "$1" "$2" > servidor/android_arm64.json
}

printf '#!/bin/sh\n' > bin/bash
chmod 755 bin/bash
agy < /dev/null 2> error && fallo "abrió sin descargar"
grep -q "agy update" error || fallo "no dice cómo descargarlo: $(cat error)"
agy update > /dev/null 2>&1 && fallo "instaló sin servidor"

publicar 1.0.0
agy update > /dev/null || fallo "no instala"
es "abre sin servidor" "$bajadas/1.0.0/antigravity --no-server -p a b|1" "$(agy -p 'a b')"
es "sin argumentos" "$bajadas/1.0.0/antigravity --no-server|1" "$(agy)"
es "órdenes tal cual" "$bajadas/1.0.0/antigravity conversations list|1" "$(agy conversations list)"

publicar 1.0.1
echo otro >> servidor/cli.tar.gz
agy update > /dev/null 2>&1 && fallo "aceptó un programa que no es el original"
publicar 1.0.1 https://example.com
agy update > /dev/null 2>&1 && fallo "aceptó otra dirección"
es "sigue la anterior" 1.0.0 "$(cat "$bajadas/actual")"
[ ! -d "$bajadas/parcial" ] && [ ! -d "$bajadas/1.0.1" ] || fallo "quedan restos"

publicar 1.0.1
agy update > /dev/null || fallo "no actualiza"
publicar 1.0.2
agy update > /dev/null || fallo "no actualiza otra vez"
es "solo quedan dos versiones" "1.0.1 1.0.2 actual" "$(ls "$bajadas" | tr '\n' ' ' | sed 's/ $//')"
agy install > /dev/null 2>&1 && fallo "aceptó install"
exit 0
