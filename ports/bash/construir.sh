#!/usr/bin/env bash
# Compila bash para Android arm64 (API 28) con el NDK y deja en src/ lo que instala el port; las sumas, en SHA256SUMS.
#
#   ports/bash/construir.sh          # rehace src/ y SHA256SUMS
#   ports/bash/construir.sh --pc     # para probar aquí: lo mismo para este Linux, en salida/bash-pc/src
#   ports/bash/construir.sh --qemu   # el de Android, pero abre los programas con $QEMU; en salida/bash-qemu/src
#
# Necesita: el NDK del SDK de Android, make, patch, curl y red.
set -euo pipefail

BASH_V=5.3  BASH_SHA=0d5cd86965f869a26cf64f4b71be7b96f90a3ba8b3d74e27e8e9d9d5550f31ba
NIVEL=20    NIVEL_SHA=67aa3c11559c91dde818a8466a6a0b312de5f42b0c3f6b90cdd61ec4b7c8fd4d # los parches 1 a 20, seguidos

PORT=$(cd "$(dirname "$0")" && pwd)
RAIZ=$(cd "$PORT/../.." && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
export LC_ALL=C TZ=UTC
DESTINO=android ABRIR='"/system/bin/linker64"' MAQUINA=EM_AARCH64
case ${1:-} in
'') ;;
--pc) DESTINO=pc ABRIR='"/lib64/ld-linux-x86-64.so.2"' MAQUINA=EM_X86_64 ;;
--qemu)
    DESTINO=qemu
    # Son varias palabras.
    # shellcheck disable=SC2086
    ABRIR=$(printf '"%s",' $QEMU)
    ;;
*) echo "Uso: construir.sh [--pc | --qemu]" >&2; exit 2 ;;
esac
OBRA=$RAIZ/salida/bash-$DESTINO SRC=$PORT/src
[ $DESTINO = android ] || SRC=$OBRA/src
mkdir -p "$OBRA" "$RAIZ/salida/bajado"
BAJADO=$RAIZ/salida/bajado
[ -x "$LLVM/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }

[ -f "$BAJADO/bash.tar.gz" ] || curl -sfL -o "$BAJADO/bash.tar.gz" "https://ftp.gnu.org/gnu/bash/bash-$BASH_V.tar.gz"
if [ ! -f "$BAJADO/bash.patches" ]; then
    for i in $(seq -w 1 $NIVEL); do
        curl -sfL "https://ftp.gnu.org/gnu/bash/bash-$BASH_V-patches/bash${BASH_V/./}-0$i"
    done > "$BAJADO/bash.patches"
fi
sha256sum -c --quiet - <<FIN
$BASH_SHA  $BAJADO/bash.tar.gz
$NIVEL_SHA  $BAJADO/bash.patches
FIN
rm -rf "$OBRA/bash"
mkdir "$OBRA/bash"
tar xf "$BAJADO/bash.tar.gz" -C "$OBRA/bash" --strip-components=1
patch -s -d "$OBRA/bash" -p0 < "$BAJADO/bash.patches"
patch -s -d "$OBRA/bash" -p1 < "$PORT/parches/android.patch"
{
    echo "#define AURX_ABRIR ${ABRIR%,}"
    echo "#define AURX_MAQUINA $MAQUINA"
    cat "$RAIZ/tools/ejecutar.h"
} > "$OBRA/bash/ejecutar.h"

OPCIONES="-Os -ffile-prefix-map=$OBRA=. -ffile-prefix-map=$NDK=ndk"
PARA_CONFIGURE=(--prefix=/bash --disable-nls --without-bash-malloc --enable-multibyte --without-curses)
if [ $DESTINO = pc ]; then
    export CC=cc STRIP=strip
else
    export CC=$LLVM/aarch64-linux-android28-clang AR=$LLVM/llvm-ar RANLIB=$LLVM/llvm-ranlib STRIP=$LLVM/llvm-strip
    export LDFLAGS=-Wl,-z,max-page-size=16384 CC_FOR_BUILD=cc
    # Lo que configure no puede averiguar al compilar para otro equipo.
    PARA_CONFIGURE+=(--host=aarch64-linux-android bash_cv_job_control_missing=present bash_cv_sys_siglist=yes
        bash_cv_func_sigsetjmp=present bash_cv_unusable_rtsigs=no bash_cv_dev_fd=whacky bash_cv_dev_stdin=present
        bash_cv_getcwd_malloc=yes bash_cv_wcwidth_broken=no ac_cv_func_mbsnrtowcs=no)
fi
# La biblioteca termcap de bash y no la del sistema, que Android no tiene.
PARA_CONFIGURE+=(bash_cv_termcap_lib=gnutermcap)
(
    cd "$OBRA/bash"
    CFLAGS="$OPCIONES -Wno-implicit-function-declaration" ./configure "${PARA_CONFIGURE[@]}"
    make -j"$(nproc)" bash
) > "$OBRA/obra.log" 2>&1 || { grep -E 'error|undefined' "$OBRA/obra.log" | head -20; tail -5 "$OBRA/obra.log"; exit 1; }

rm -rf "$SRC"
mkdir -p "$SRC/bin" "$SRC/licencias"
"$STRIP" -o "$SRC/bin/bash" "$OBRA/bash/bash"
cp "$OBRA/bash/COPYING" "$SRC/licencias/bash.txt"
[ $DESTINO = android ] || exit 0
find "$SRC" -type f -exec chmod 644 {} +
if grep -rlaF -e "$OBRA" -e "$HOME" "$SRC"; then
    echo "Esos archivos llevan rutas de este equipo" >&2
    exit 1
fi
(cd "$PORT" && find src -type f | sort | xargs sha256sum > SHA256SUMS)
du -sh "$SRC"
