# El script, con un linker64 y un servidor falsos: nada sale a la red. Los programas de ARM se prueban con qemu.
fallo() { echo "$*" >&2; exit 1; }
es() { # descripción esperado obtenido
    [ "$2" = "$3" ] || fallo "$1: esperaba «$2» y dio «$3»"
}
mkdir -p "$HOME/bin" servidor
export AURX_LINKER=$HOME/bin/linker PATH="$HOME/bin:$PATH"
base=$HOME/.local/share/claude-code
bajadas=$base/descargado
cat > bin/linker <<'FIN'
#!/bin/sh
programa=$1
shift
case $programa in
*/lib/curl)
    for url; do :; done
    cat "$HOME/servidor/${url##*/}" 2> /dev/null || exit 22
    ;;
*/lib/cargador) echo "$@|$CLAUDE_CODE_SHELL|$DISABLE_UPDATES|$AURX_ETC" ;;
esac
FIN
chmod 755 bin/linker
publicar() { # versión: la pone en el servidor
    mkdir -p package
    echo "programa $1" > package/claude
    tar czf "servidor/claude-code-linux-arm64-musl-$1.tgz" package/claude
    set -- "$1" $(sha256sum package/claude)
    printf '{\n "version": "%s",\n "platforms": {\n  "linux-arm64": {\n   "checksum": "%064d"\n  },\n  "linux-arm64-musl": {\n   "binary": "claude",\n   "checksum": "%s",\n   "size": 1\n  }\n }\n}\n' "$1" 0 "$2" > servidor/manifest.json
    echo "$1" > servidor/latest
}

printf '#!/bin/sh\n' > bin/bash
chmod 755 bin/bash
claude < /dev/null 2> error && fallo "abrió sin descargar"
grep -q "claude update" error || fallo "no dice cómo descargarlo: $(cat error)"
claude update > /dev/null 2>&1 && fallo "instaló sin servidor"

publicar 1.0.0
claude update > /dev/null || fallo "no instala"
es "abre con sus argumentos" "$bajadas/1.0.0/claude -p a b|$HOME/bin/bash|1|$HOME/.local/state/claude-code/etc" "$(claude -p 'a b')"
es "usuario" "$HOME" "$(cut -d: -f6 "$HOME/.local/state/claude-code/etc/passwd")"
grep -q '^nameserver ' "$HOME/.local/state/claude-code/etc/resolv.conf" || fallo "sin resolv.conf"

publicar 1.0.1
echo otro > package/claude
tar czf servidor/claude-code-linux-arm64-musl-1.0.1.tgz package/claude
claude update > /dev/null 2>&1 && fallo "aceptó un programa que no es el original"
es "sigue la anterior" 1.0.0 "$(cat "$bajadas/actual")"
[ ! -d "$bajadas/parcial" ] && [ ! -d "$bajadas/1.0.1" ] || fallo "quedan restos"
claude update ../../x > /dev/null 2>&1 && fallo "aceptó una versión con barras"

publicar 1.0.1
claude update > /dev/null || fallo "no actualiza"
publicar 1.0.2
claude update > /dev/null || fallo "no actualiza otra vez"
es "solo quedan dos versiones" "1.0.1 1.0.2 actual" "$(ls "$bajadas" | tr '\n' ' ' | sed 's/ $//')"
claude update 1.0.1 > /dev/null || fallo "no vuelve atrás"
es "vuelve atrás" "$bajadas/1.0.1/claude" "$(claude | cut -d'|' -f1)"
claude install > /dev/null 2>&1 && fallo "aceptó install"
exit 0
