#!/usr/bin/env bash
# Compila para Android arm64 lo que Claude Code necesita para abrirse allí: un cargador, musl y curl. Claude
# Code no está aquí: es de Anthropic y lo descarga quien lo usa, con «claude».
#
#   ports/claude-code/construir.sh            # rehace src/ y SHA256SUMS
#   ports/claude-code/construir.sh --qemu     # igual, pero abre los programas con $QEMU; en salida/claude-code-qemu/src
#
# Necesita: lo mismo que tools/curl.sh. QEMU es, por ejemplo, «qemu-aarch64-static -L raíz-de-Android».
set -euo pipefail

MUSL=1.2.6  MUSL_SHA=d585fd3b613c66151fc3249e8ed44f77020cb5e6c1e635a616d3f9f82460512a

PORT=$(cd "$(dirname "$0")" && pwd)
RAIZ=$(cd "$PORT/../.." && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64
export LC_ALL=C TZ=UTC
OBRA=$RAIZ/salida/claude-code SRC=$PORT/src DEFINICIONES=
case ${1:-} in
'') ;;
--qemu)
    OBRA=$OBRA-qemu
    SRC=$OBRA/src
    # Son varias palabras.
    # shellcheck disable=SC2086
    ABRIR=$(printf '"%s",' $QEMU)
    DEFINICIONES="#define AURX_ABRIR ${ABRIR%,}
#define AURX_NETD \"$OBRA/netd\""
    ;;
*) echo "Uso: construir.sh [--qemu]" >&2; exit 2 ;;
esac
[ -x "$LLVM/bin/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
BAJADO=$RAIZ/salida/bajado
mkdir -p "$OBRA" "$BAJADO"
OPCIONES="-Os -ffile-prefix-map=$OBRA=. -ffile-prefix-map=$PORT=port -ffile-prefix-map=$NDK=ndk"
ENLACE="-Wl,-z,max-page-size=16384"

bajar() { # url sha256 nombre
    [ -f "$BAJADO/$3" ] || curl -sfL -o "$BAJADO/$3" "$1"
    echo "$2  $BAJADO/$3" | sha256sum -c --quiet -
}

echo "=== musl"
bajar "https://musl.libc.org/releases/musl-$MUSL.tar.gz" $MUSL_SHA musl.tar.gz
rm -rf "$OBRA/musl"
mkdir "$OBRA/musl"
tar xf "$BAJADO/musl.tar.gz" -C "$OBRA/musl" --strip-components=1
patch -s -d "$OBRA/musl" -p1 < "$PORT/parches/musl.patch"
mkdir "$OBRA/musl/src/aurx"
{ echo "$DEFINICIONES"; cat "$PORT/c/aurx.c"; } > "$OBRA/musl/src/aurx/aurx.c"
cp "$PORT/c/aurx.h" "$RAIZ/tools/ejecutar.h" "$OBRA/musl/src/internal/"
(
    cd "$OBRA/musl"
    CC="$LLVM/bin/clang --target=aarch64-linux-musl" AR=$LLVM/bin/llvm-ar RANLIB=$LLVM/bin/llvm-ranlib \
        LIBCC=$(echo "$LLVM"/lib/clang/*/lib/linux/libclang_rt.builtins-aarch64-android.a) \
        CFLAGS="$OPCIONES" LDFLAGS="-fuse-ld=lld $ENLACE" ./configure --target=aarch64 --disable-static --prefix=/musl
    make -j"$(nproc)" lib/libc.so
) > "$OBRA/musl.log" 2>&1 || { tail -30 "$OBRA/musl.log"; exit 1; }

echo "=== cargador y curl"
# shellcheck disable=SC2086
"$LLVM/bin/aarch64-linux-android28-clang" $OPCIONES -Wall -Wextra -Werror $ENLACE -o "$OBRA/cargador" "$PORT/c/cargador.c"
"$RAIZ/tools/curl.sh" | tail -1

echo "=== $SRC"
rm -rf "$SRC"
mkdir -p "$SRC/lib" "$SRC/licencias"
strip() { "$LLVM/bin/llvm-strip" -o "$2" "$1"; }
strip "$OBRA/cargador" "$SRC/lib/cargador"
strip "$OBRA/musl/lib/libc.so" "$SRC/lib/ld-musl-aarch64.so.1"
cp "$RAIZ/salida/curl-android/curl" "$SRC/lib/curl"
cp "$RAIZ"/salida/curl-android/licencias/* "$SRC/licencias/"
cp "$OBRA/musl/COPYRIGHT" "$SRC/licencias/musl.txt"
find "$SRC" -type f -exec chmod 644 {} +
[ -z "$DEFINICIONES" ] || exit 0

if grep -rlaF -e "$OBRA" -e "$HOME" "$SRC"; then
    echo "Esos archivos llevan rutas de este equipo" >&2
    exit 1
fi
(cd "$PORT" && find src -type f | sort | xargs sha256sum > SHA256SUMS)
du -sh "$SRC"
