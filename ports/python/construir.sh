#!/usr/bin/env bash
# Prepara Python para Android arm64: el de python.org, con un programa `python3`, parches y pip. Lo deja en src/, que
# es lo que instala el port; las sumas, en SHA256SUMS.
#
#   ports/python/construir.sh       # Android
#   ports/python/construir.sh --pc  # para probar aquí: lo mismo con un Python para este Linux, en salida/python-pc/src
#
# Necesita: el NDK del SDK de Android, curl, unzip, patch y python3.
set -euo pipefail

PYTHON=3.14.11
ANDROID_SHA=7d4ee7897a964d7045a4f0938d19491583a5e747165d69ad25dfa038189e8ab4
PC=20261215  PC_SHA=af8720bd1e0d71d84f3da6cbf0d8ac93fc1bc381e868f173c880a3f134bd0b19
PATCHELF=0.19.3.0  PATCHELF_SHA=1668a30fcc414debbb1604cd0a361b2f28a33a0ff6e74a74bc71766ee746e21f
ZSTD_SHA=7055266497633c9025b777c78eb7235af13922117480ed5c674677adc381c9d8
# Las versiones de OpenSSL, bzip2, zstd y xz son las de android.py, dentro del paquete de python.org.

PORT=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
export LC_ALL=C TZ=UTC

DESTINO=android
case ${1:-} in
'') ;;
--pc) DESTINO=pc ;;
*) echo "Uso: construir.sh [--pc]" >&2; exit 2 ;;
esac
OBRA=${OBRA:-$PORT/../../salida}/python-$DESTINO
mkdir -p "$OBRA/bajado"
OBRA=$(cd "$OBRA" && pwd)
rm -rf "${OBRA:?}/python"
mkdir "$OBRA/python"

bajar() { # url sha256 nombre
    [ -f "$OBRA/bajado/$3" ] || curl -sfL -o "$OBRA/bajado/$3" "$1"
    echo "$2  $OBRA/bajado/$3" | sha256sum -c --quiet -
}

if [ $DESTINO = android ]; then
    [ -x "$LLVM/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
    CC=$LLVM/aarch64-linux-android28-clang STRIP=$LLVM/llvm-strip SRC=$PORT/src
    bajar "https://www.python.org/ftp/python/$PYTHON/python-$PYTHON-aarch64-linux-android.tar.gz" $ANDROID_SHA python.tar.gz
    bajar "https://files.pythonhosted.org/packages/py3/p/patchelf/patchelf-$PATCHELF-py3-none-manylinux1_x86_64.manylinux_2_5_x86_64.musllinux_1_1_x86_64.whl" $PATCHELF_SHA patchelf.zip
    tar xf "$OBRA/bajado/python.tar.gz" -C "$OBRA/python"
    BASE=$OBRA/python/prefix
else
    CC=cc STRIP=strip SRC=$OBRA/src
    bajar "https://github.com/astral-sh/python-build-standalone/releases/download/$PC/cpython-$PYTHON%2B$PC-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" $PC_SHA python.tar.gz
    tar xf "$OBRA/bajado/python.tar.gz" -C "$OBRA/python"
    BASE=$OBRA/python/python
fi
CRUDO=https://raw.githubusercontent.com
bajar "$CRUDO/python/cpython/v$PYTHON/Doc/license.rst" 8a7329b25131f64b2bea284155f0824876b1af9f4a2f970e6335751d97dfa6dd python-incluye.txt
bajar "$CRUDO/openssl/openssl/openssl-3.5.0/LICENSE.txt" 7d5450cb2d142651b8afa315b5f238efc805dad827d91ba367d8516bc9d49e7a openssl.txt
bajar "$CRUDO/facebook/zstd/v1.6.0/LICENSE" $ZSTD_SHA zstd.txt
bajar "$CRUDO/tukaani-project/xz/v5.4.6/COPYING" 29a1e305b2e34eefe5d4602d00cde1d528b71c5d9f2eec5106972cf6ddb6f73f xz.txt
bajar https://gitlab.com/bzip2/bzip2/-/raw/bzip2-1.0.8/LICENSE c6dbbf828498be844a89eaa3b84adbab3199e342eb5cb2ed2f0d4ba7ec0f38a3 bzip2.txt

rm -rf "$SRC"
mkdir -p "$SRC/bin" "$SRC/lib" "$SRC/licencias"
LIB=$SRC/lib/python3.14

# Sin lo que en la tablet no sirve: tests, ventanas de Tk y lo necesario para compilar extensiones en C.
cp -r "$BASE/lib/python3.14" "$SRC/lib/"
cp "$LIB/LICENSE.txt" "$SRC/licencias/python.txt"
(cd "$LIB" && rm -rf test idlelib tkinter turtledemo turtle.py config-3.14-* site-packages LICENSE.txt \
    lib-dynload/_test* lib-dynload/_ctypes_test* lib-dynload/*xx* lib-dynload/_tkinter*)
rm -f "$LIB"/lib-dynload/readline.*
find "$SRC" -name __pycache__ -prune -exec rm -rf {} +
if [ $DESTINO = android ]; then
    cp "$BASE"/lib/{libpython3.14,libpython3,libcrypto_python,libssl_python,libsqlite3_python}.so "$SRC/lib/"
    unzip -qoj "$OBRA/bajado/patchelf.zip" '*/patchelf' -d "$OBRA/python"
    chmod +x "$OBRA/python/patchelf"
    # Android busca las bibliotecas de una extensión en su RUNPATH, y esta compilación no lo trae.
    rpath() { "$OBRA/python/patchelf" --page-size 16384 --set-rpath "$1" "${@:2}"; }
    rpath '$ORIGIN/../..' "$LIB"/lib-dynload/{_ssl,_hashlib,_sqlite3}.*.so
    rpath '$ORIGIN' "$SRC/lib/libssl_python.so"
else
    cp "$BASE"/lib/{libpython3.14.so.1.0,libpython3.so,libncursesw.so.6} "$SRC/lib/"
fi

patch -d "$LIB" -p1 --no-backup-if-mismatch < "$PORT/parches/android.patch"
cp "$PORT"/lib/*.py "$LIB/"
if [ $DESTINO = pc ]; then
    sed -i 's|/system/bin/linker64|/lib64/ld-linux-x86-64.so.2|; s|/system/bin/sh|/bin/sh|' "$LIB/_terxminator.py"
fi

# pip, sin sus programas: Android no los dejaría ejecutar. «pip install» instala en ~/.local, no dentro del port.
mkdir "$LIB/site-packages"
unzip -q "$LIB"/ensurepip/_bundled/pip-*.whl -d "$LIB/site-packages"
printf '[install]\nuser = true\n\n[global]\ndisable-pip-version-check = true\n' > "$SRC/pip.conf"
printf '#!/system/bin/sh\nexec python3 -m pip "$@"\n' > "$SRC/bin/pip"

# libpython3.so solo se enlaza para que esté cargada: la piden las extensiones hechas para cualquier versión.
"$CC" -O2 -Wall -Wextra -Werror -fPIE -pie -ffile-prefix-map="$PORT=." -I"$BASE/include/python3.14" \
    "$PORT/c/python3.c" -o "$SRC/bin/python3" -L"$BASE/lib" -Wl,--no-as-needed -lpython3.14 -lpython3 \
    -Wl,-rpath,'$ORIGIN/../lib' -Wl,--enable-new-dtags -Wl,-z,max-page-size=16384 -Wl,--allow-shlib-undefined
"$STRIP" "$SRC/bin/python3"

cp "$OBRA"/bajado/*.txt "$SRC/licencias/"
find "$SRC" -type f -exec chmod 644 {} +
if grep -rlaF -e "$OBRA" -e "$HOME" "$SRC"; then
    echo "Esos archivos llevan rutas de este equipo" >&2
    exit 1
fi
[ $DESTINO = pc ] || (cd "$PORT" && find src -type f | sort | xargs -d '\n' sha256sum > SHA256SUMS)
du -sh "$SRC"
