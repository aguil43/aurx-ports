#!/system/bin/sh
# Abre Antigravity CLI en Terxminator. La primera vez lo descarga de los servidores de Google, porque no se puede
# redistribuir, y comprueba que es el original.
#
#   agy                         como siempre
#   agy update                  instala la última versión
#
# AURX_LINKER es solo para las pruebas.
base=$HOME/.local/share/antigravity
bajadas=$base/descargado
linker=${AURX_LINKER:-/system/bin/linker64}
manifiesto=https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/android_arm64.json

fallo() {
    echo "agy: $*" >&2
    exit 1
}

bajar() {
    "$linker" "$base/lib/curl" -fL --retry 2 --connect-timeout 20 "$@"
}

campo() { # nombre: su valor en el manifiesto
    echo "$datos" | sed -n 's/.*"'"$1"'":"\([^"]*\)".*/\1/p'
}

instalar() {
    datos=$(bajar -sS "$manifiesto" | tr -d ' \n\r')
    version=$(campo version) url=$(campo url) suma=$(campo sha512)
    case $version in
    *[!0-9.]* | '' | .* | *..* | *.) fallo "no puedo consultar la última versión; ¿hay conexión?" ;;
    esac
    case $url in
    https://storage.googleapis.com/antigravity-public/*) ;;
    *) fallo "la dirección de la descarga ha cambiado, y no la conozco: $url" ;;
    esac
    [ ${#suma} = 128 ] || fallo "falta la suma de comprobación; no se ha instalado"
    if [ -f "$bajadas/$version/antigravity" ]; then
        echo "$version" > "$bajadas/actual" || exit
        echo "Antigravity CLI $version ya está instalado."
        return
    fi

    parcial=$bajadas/parcial
    rm -rf "$parcial"
    mkdir -p "$parcial/nuevo" || exit
    echo "Descargando Antigravity CLI $version de Google (90 MB; ocupa 290)…"
    bajar --progress-bar -o "$parcial/agy.tar.gz" "$url"
    set -- $(sha512sum "$parcial/agy.tar.gz" 2> /dev/null)
    if [ "$1" != "$suma" ]; then
        rm -rf "$parcial"
        fallo "la descarga está incompleta o no es la original; no se ha instalado"
    fi
    if ! tar xzf "$parcial/agy.tar.gz" -C "$parcial/nuevo" antigravity; then
        rm -rf "$parcial"
        fallo "no se pudo extraer; ¿queda espacio?"
    fi
    chmod 755 "$parcial/nuevo/antigravity"
    rm -rf "${bajadas:?}/$version"
    mv "$parcial/nuevo" "$bajadas/$version" || exit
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
    echo "Antigravity CLI $version instalado."
}

case ${1:-} in
update)
    instalar
    exit
    ;;
install) fallo "aquí se instala y actualiza con: agy update" ;;
esac
# Lanza sus órdenes con bash, y la shell de Android no le vale.
command -v bash > /dev/null || fallo "falta bash; instálalo con: aurx install bash"

actual=$(cat "$bajadas/actual" 2> /dev/null)
if [ -z "$actual" ] || [ ! -f "$bajadas/$actual/antigravity" ]; then
    [ -t 0 ] && [ -t 2 ] || fallo "falta descargar Antigravity CLI; ejecuta: agy update"
    echo "Antigravity CLI es de Google y no viene en este paquete. Se descarga de sus servidores, con sus" >&2
    echo "condiciones: https://antigravity.google/terms" >&2
    printf '¿Descargarlo ahora? Son 90 MB, y ocupa 290. [s/N] ' >&2
    read -r respuesta
    case $respuesta in
    [sSyY]*) instalar ;;
    *) exit 1 ;;
    esac
    actual=$(cat "$bajadas/actual")
fi

# No puede lanzarse a sí mismo ni a los programas que extrae: Android no lo deja. Por eso va sin su servidor
# compartido, sin su actualizador y sin su ripgrep; busca con el grep de Android.
export AGY_CLI_DISABLE_AUTO_UPDATE=1 ANTIGRAVITY_DISABLE_EMBEDDED_RIPGREP=true
unset LD_PRELOAD LD_LIBRARY_PATH
case ${1:-} in
'' | -*) set -- --no-server "$@" ;;
esac
exec "$linker" "$bajadas/$actual/antigravity" "$@"
