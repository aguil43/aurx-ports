#!/system/bin/sh
# Abre Claude Code en Terxminator. La primera vez lo descarga de los servidores de Anthropic, porque no se puede
# redistribuir, y comprueba que es el original.
#
#   claude                      como siempre
#   claude update [versión]     instala la última, o la que se diga
#
# AURX_LINKER es solo para las pruebas.
PROBADA=2.1.358 # la que se instala la primera vez

base=$HOME/.local/share/claude-code
estado=$HOME/.local/state/claude-code
bajadas=$base/descargado
linker=${AURX_LINKER:-/system/bin/linker64}
oficial=https://downloads.claude.ai/claude-code-releases
npm=https://registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64-musl/-

fallo() {
    echo "claude: $*" >&2
    exit 1
}

bajar() {
    "$linker" "$base/lib/curl" -fL --retry 2 --connect-timeout 20 "$@"
}

instalar() { # versión, o nada para la última
    version=$1
    if [ -z "$version" ]; then
        version=$(bajar -sS "$oficial/latest") || fallo "no puedo consultar la última versión; ¿hay conexión?"
    fi
    case $version in
    *[!0-9.]* | '' | .* | *..* | *.) fallo "«$version» no es una versión" ;;
    esac
    if [ -f "$bajadas/$version/claude" ]; then
        echo "$version" > "$bajadas/actual" || exit
        echo "Claude Code $version ya está instalado."
        return
    fi
    suma=$(bajar -sS "$oficial/$version/manifest.json" | tr -d ' \n\r' |
        sed -n 's/.*"linux-arm64-musl":{[^}]*"checksum":"\([0-9a-f]*\)".*/\1/p')
    [ ${#suma} = 64 ] || fallo "no encuentro la versión $version; ¿hay conexión?"

    parcial=$bajadas/parcial
    rm -rf "$parcial"
    mkdir -p "$parcial" || exit
    echo "Descargando Claude Code $version de Anthropic (165 MB; ocupa 342)…"
    bajar --progress-bar "$npm/claude-code-linux-arm64-musl-$version.tgz" | tar xzf - -C "$parcial" package/claude
    set -- $(sha256sum "$parcial/package/claude" 2> /dev/null)
    if [ "$1" != "$suma" ]; then
        rm -rf "$parcial"
        fallo "la descarga está incompleta o no es la original; no se ha instalado"
    fi
    chmod 755 "$parcial/package/claude"
    rm -rf "${bajadas:?}/$version"
    mv "$parcial/package" "$bajadas/$version" || exit
    rm -rf "$parcial"
    anterior=$(cat "$bajadas/actual" 2> /dev/null)
    echo "$version" > "$bajadas/actual" || exit
    # Se guarda la anterior: puede estar abierta en otra ventana.
    for carpeta in "$bajadas"/*/; do
        carpeta=${carpeta%/}
        case ${carpeta##*/} in
        "$version" | "$anterior") ;;
        *) rm -rf "$carpeta" ;;
        esac
    done
    echo "Claude Code $version instalado."
}

case ${1:-} in
update | upgrade)
    instalar "${2:-}"
    exit
    ;;
install) fallo "aquí se instala con: claude update [versión]" ;;
esac
# Claude Code no funciona con la shell de Android.
bash=$(command -v bash) || fallo "falta bash; instálalo con: aurx install bash"

actual=$(cat "$bajadas/actual" 2> /dev/null)
if [ -z "$actual" ] || [ ! -f "$bajadas/$actual/claude" ]; then
    [ -t 0 ] && [ -t 2 ] || fallo "falta descargar Claude Code; ejecuta: claude update"
    echo "Claude Code es de Anthropic y no viene en este paquete. Se descarga de sus servidores, con sus condiciones:" >&2
    echo "https://code.claude.com/docs/en/legal-and-compliance" >&2
    printf '¿Descargarlo ahora? Son 165 MB, y ocupa 342. [s/N] ' >&2
    read -r respuesta
    case $respuesta in
    [sSyY]*) instalar "$PROBADA" ;;
    *) exit 1 ;;
    esac
    actual=$PROBADA
fi

# Lo que un Linux tiene en /etc y Android no. Los nombres los resuelve Android; estos servidores solo se usan si no.
mkdir -p "$estado/etc" || exit
[ -f "$estado/etc/resolv.conf" ] || printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$estado/etc/resolv.conf"
echo "$(id -un):x:$(id -u):$(id -g)::$HOME:/system/bin/sh" > "$estado/etc/passwd"
echo "$(id -gn):x:$(id -g):" > "$estado/etc/group"
if [ -z "${TZ:-}" ]; then
    TZ=$(getprop persist.sys.timezone 2> /dev/null)
    [ -n "$TZ" ] && export TZ || unset TZ
fi
unset LD_PRELOAD LD_LIBRARY_PATH

export AURX_ETC="$estado/etc" CLAUDE_CODE_SHELL="$bash"
export CLAUDE_CODE_TMPDIR="${CLAUDE_CODE_TMPDIR:-${TMPDIR:-$HOME}}" DISABLE_UPDATES=1 DISABLE_INSTALLATION_CHECKS=1
exec "$linker" "$base/lib/cargador" "$bajadas/$actual/claude" "$@"
