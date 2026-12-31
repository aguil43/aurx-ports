#!/usr/bin/env bash
# Compila la orden «curl» para Android arm64, solo con HTTPS, para los ports que descargan algo.
#
#   tools/curl.sh          # salida/curl-android/curl, y sus licencias en salida/curl-android/licencias
#   tools/curl.sh --pc     # lo mismo para este Linux, en salida/curl-pc
#
# Usa los certificados de Android. Necesita: el NDK y el CMake del SDK de Android, make y red. Las versiones son
# las de ports/git: **si allí se actualizan por seguridad, aquí también**, y se rehacen los ports que lo llevan.
set -euo pipefail

CURL=8.24.0  CURL_SHA=fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
TLS=4.3.0    TLS_SHA=1c87cba094cb40f097ebe0eba440a74939b71dab4e1d0d566bc90749ff381d18

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
export PATH=${CMAKE_DIR:-$SDK/cmake/3.31.5/bin}:$PATH LC_ALL=C TZ=UTC
case ${1:-} in
'')
    DESTINO=android STRIP=$LLVM/llvm-strip CERTIFICADOS=/system/etc/security/cacerts
    export CC=$LLVM/aarch64-linux-android28-clang AR=$LLVM/llvm-ar RANLIB=$LLVM/llvm-ranlib
    PARA_CONFIGURE=(--host=aarch64-linux-android)
    PARA_CMAKE=(-DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a
        -DANDROID_PLATFORM=android-28)
    ;;
--pc)
    DESTINO=pc STRIP=strip CERTIFICADOS=/etc/ssl/certs PARA_CONFIGURE=() PARA_CMAKE=()
    export CC=cc AR=ar RANLIB=ranlib
    ;;
*) echo "Uso: curl.sh [--pc]" >&2; exit 2 ;;
esac
OBRA=$RAIZ/salida/curl-$DESTINO
[ -x "$LLVM/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
[ ! -f "$OBRA/curl" ] || { echo "$OBRA/curl ya está; bórralo para rehacerlo"; exit 0; }
mkdir -p "$OBRA"
OPCIONES="-Os -fPIC -ffunction-sections -fdata-sections -ffile-prefix-map=$OBRA=. -ffile-prefix-map=$NDK=ndk"

bajar() { # url sha256 carpeta
    local archivo=$OBRA/${1##*/}
    [ -f "$archivo" ] || curl -sfL -o "$archivo" "$1"
    echo "$2  $archivo" | sha256sum -c --quiet -
    rm -rf "${OBRA:?}/$3"
    mkdir "$OBRA/$3"
    tar xf "$archivo" -C "$OBRA/$3" --strip-components=1
}

bajar "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$TLS/mbedtls-$TLS.tar.bz2" $TLS_SHA mbedtls
cmake -S "$OBRA/mbedtls" -B "$OBRA/mbedtls/obra" "${PARA_CMAKE[@]}" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="$OPCIONES" -DCMAKE_INSTALL_PREFIX="$OBRA/raiz" -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF
cmake --build "$OBRA/mbedtls/obra" -j "$(nproc)"
cmake --install "$OBRA/mbedtls/obra"

bajar "https://curl.se/download/curl-$CURL.tar.xz" $CURL_SHA curl-src
cd "$OBRA/curl-src"
CFLAGS=$OPCIONES CPPFLAGS="-I$OBRA/raiz/include" LDFLAGS="-L$OBRA/raiz/lib -Wl,--gc-sections -Wl,-z,max-page-size=16384" \
    ./configure "${PARA_CONFIGURE[@]}" --prefix=/curl --disable-shared --enable-static \
    --with-mbedtls="$OBRA/raiz" --without-zlib --without-ca-bundle --with-ca-path="$CERTIFICADOS" \
    --without-libpsl --without-brotli --without-zstd --without-nghttp2 --without-libidn2 --without-libssh2 \
    --disable-ldap --disable-ldaps --disable-ftp --disable-file --disable-dict --disable-telnet --disable-tftp \
    --disable-pop3 --disable-imap --disable-smtp --disable-smb --disable-gopher --disable-mqtt --disable-rtsp \
    --disable-ipfs --disable-websockets --disable-docs --disable-manual --disable-ntlm --disable-unix-sockets
make -j"$(nproc)"
mkdir -p "$OBRA/licencias"
cp COPYING "$OBRA/licencias/curl.txt"
cp "$OBRA/mbedtls/LICENSE" "$OBRA/licencias/mbedtls.txt"
"$STRIP" -o "$OBRA/curl" src/curl
if grep -qaF -e "$HOME" "$OBRA/curl"; then
    echo "curl lleva rutas de este equipo" >&2
    rm "$OBRA/curl"
    exit 1
fi
ls -l "$OBRA/curl"
