#!/usr/bin/env bash
# Compila git para Android arm64 (API 28) con el NDK y deja en src/ lo que instala el port; las sumas, en SHA256SUMS.
#
#   ports/git/construir.sh          # lo ya hecho se salta
#   ports/git/construir.sh --clean  # desde cero
#   ports/git/construir.sh --pc     # para probar aquí: lo mismo compilado para este Linux, en salida/git-pc/src
#
# Necesita: el NDK y el CMake del SDK de Android, make, curl y red para bajar el código.
# Zlib, mbedTLS y curl van dentro de los binarios: de Android solo se usan libc, libm y libdl.
set -euo pipefail

GIT=2.98.0   GIT_SHA=e47d8a27b093a7f1c3bb7dd0b11af9a9f187b14b62349033f45e7e3c7ad15725
CURL=8.24.0  CURL_SHA=fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
TLS=4.3.0    TLS_SHA=1c87cba094cb40f097ebe0eba440a74939b71dab4e1d0d566bc90749ff381d18
ZLIB=1.4     ZLIB_SHA=4f11c512053d7bab8d9e9b89bde3575add3e4c50a383b42ef6cb837035fc5a7c

PORT=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
CMAKE_DIR=${CMAKE_DIR:-$SDK/cmake/3.31.5/bin}
JOBS=$(nproc)

DESTINO=android CLEAN=
for opcion; do
    case $opcion in
    --pc) DESTINO=pc ;;
    --clean) CLEAN=1 ;;
    *) echo "Uso: construir.sh [--pc] [--clean]" >&2; exit 2 ;;
    esac
done
OBRA=${OBRA:-$PORT/../../salida}/git-$DESTINO

LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
[ -x "$LLVM/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
export PATH=$CMAKE_DIR:$PATH LC_ALL=C TZ=UTC

[ -z "$CLEAN" ] || rm -rf "$OBRA"
mkdir -p "$OBRA"
OBRA=$(cd "$OBRA" && pwd)
RAIZ=$OBRA/raiz

if [ $DESTINO = android ]; then
    export CC="$LLVM/aarch64-linux-android28-clang" AR="$LLVM/llvm-ar" RANLIB="$LLVM/llvm-ranlib"
    STRIP=$LLVM/llvm-strip SRC=$PORT/src SHELL_FINAL=/system/bin/sh
    CARGADOR=/system/bin/linker64 CERTIFICADOS=/system/etc/security/cacerts
    PARA_CONFIGURE=(--host=aarch64-linux-android)
    PARA_CMAKE=(-DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a
        -DANDROID_PLATFORM=android-28)
    PTHREAD=
else
    export CC=cc AR=ar RANLIB=ranlib
    STRIP=strip SRC=$OBRA/src SHELL_FINAL=/bin/sh
    CARGADOR=/lib64/ld-linux-x86-64.so.2 CERTIFICADOS=/etc/ssl/certs
    PARA_CONFIGURE=() PARA_CMAKE=() PTHREAD=-lpthread
fi
# Sin rutas de este equipo dentro de los binarios.
OPCIONES="-O2 -fPIC -ffunction-sections -fdata-sections -ffile-prefix-map=$OBRA=. -ffile-prefix-map=$NDK=ndk"
ENLACE="-Wl,--gc-sections -Wl,-z,max-page-size=16384"

falta() { [ ! -f "$OBRA/.$1" ] && { echo "=== $1"; return 0; }; return 1; }
listo() { touch "$OBRA/.$1"; }

bajar() { # url sha256 carpeta
    local archivo=$OBRA/${1##*/}
    [ -f "$archivo" ] || curl -sfL -o "$archivo" "$1"
    echo "$2  $archivo" | sha256sum -c --quiet -
    rm -rf "${OBRA:?}/$3"
    mkdir "$OBRA/$3"
    tar xf "$archivo" -C "$OBRA/$3" --strip-components=1
}

if falta zlib; then
    bajar "https://github.com/madler/zlib/releases/download/v$ZLIB/zlib-$ZLIB.tar.xz" $ZLIB_SHA zlib
    (cd "$OBRA/zlib" && CFLAGS=$OPCIONES ./configure --static --prefix="$RAIZ" && make -j"$JOBS" libz.a && make install)
    listo zlib
fi

if falta mbedtls; then
    bajar "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$TLS/mbedtls-$TLS.tar.bz2" $TLS_SHA mbedtls
    cmake -S "$OBRA/mbedtls" -B "$OBRA/mbedtls/obra" "${PARA_CMAKE[@]}" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS="$OPCIONES" -DCMAKE_INSTALL_PREFIX="$RAIZ" -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF
    cmake --build "$OBRA/mbedtls/obra" -j "$JOBS"
    cmake --install "$OBRA/mbedtls/obra"
    listo mbedtls
fi

if falta curl; then
    bajar "https://curl.se/download/curl-$CURL.tar.xz" $CURL_SHA curl
    # Los certificados son los de Android, que se actualizan con el sistema.
    (cd "$OBRA/curl" && CFLAGS=$OPCIONES CPPFLAGS="-I$RAIZ/include" LDFLAGS="-L$RAIZ/lib $ENLACE" ./configure \
        "${PARA_CONFIGURE[@]}" --prefix="$RAIZ" --disable-shared --enable-static \
        --with-mbedtls="$RAIZ" --with-zlib="$RAIZ" --without-ca-bundle --with-ca-path="$CERTIFICADOS" \
        --without-libpsl --without-brotli --without-zstd --without-nghttp2 --without-libidn2 --without-libssh2 \
        --disable-ldap --disable-ldaps --disable-ftp --disable-file --disable-dict --disable-telnet --disable-tftp \
        --disable-pop3 --disable-imap --disable-smtp --disable-smb --disable-gopher --disable-mqtt --disable-rtsp \
        --disable-ipfs --disable-websockets --disable-docs --disable-manual --disable-ntlm --disable-unix-sockets &&
        make -C lib -j"$JOBS" && make -C lib install && make -C include install && make install-binSCRIPTS)
    listo curl
fi

if falta git; then
    bajar "https://mirrors.edge.kernel.org/pub/software/scm/git/git-$GIT.tar.xz" $GIT_SHA git
    patch -d "$OBRA/git" -p1 < "$PORT/parches/android.patch"
    listo git
fi

echo "=== compilar git"
# RUNTIME_PREFIX: busca sus archivos a partir de la ruta con que se abre. /proc/self/exe sería el cargador.
OPCIONES_GIT=(
    uname_S=Linux uname_M=aarch64 uname_O=Android uname_R=0 uname_P=unknown uname_V=0
    prefix=/git gitexecdir=libexec/git-core template_dir=share/git-core/templates sysconfdir=etc
    RUNTIME_PREFIX=YesPlease PROCFS_EXECUTABLE_PATH=
    # La shell de Android es para lo compilado; los generadores usan la de este equipo.
    SHELL_PATH=/bin/sh SHELL_PATH_SQ=$SHELL_FINAL "SHELL_PATH_CQ_SQ=\"$SHELL_FINAL\"" NO_RUST=1 NO_PERL=1 NO_PYTHON=1 NO_TCLTK=1 NO_GETTEXT=1 NO_EXPAT=1 NO_OPENSSL=1
    PTHREAD_LIBS=$PTHREAD CC_LD_DYNPATH=-L NO_ICONV=1 NO_REGEX=NeedsStartEnd NO_INSTALL_HARDLINKS=1 CSPRNG_METHOD=getrandom
    CC="$CC" AR="$AR" CURL_CONFIG="$RAIZ/bin/curl-config" CURLDIR="$RAIZ" ZLIB_PATH="$RAIZ"
    "CURL_LDFLAGS=$("$RAIZ/bin/curl-config" --static-libs)"
    # En Android el nombre completo del usuario (pw_gecos) es NULL, y git lo leería sin mirar.
    NO_GECOS_IN_PWENT=1
    DEFAULT_PAGER=more DEFAULT_EDITOR=nvim
    "CFLAGS=$OPCIONES -DELF_LINKER='\"$CARGADOR\"'" "LDFLAGS=-L$RAIZ/lib $ENLACE"
)
BINARIOS=(git git-remote-http git-sh-i18n--envsubst)
SCRIPTS=(git-sh-setup git-sh-i18n git-mergetool--lib git-submodule git-mergetool git-difftool--helper
    git-merge-octopus git-merge-one-file git-merge-resolve)
make -C "$OBRA/git" -j"$JOBS" "${OPCIONES_GIT[@]}" "${BINARIOS[@]}" "${SCRIPTS[@]}"

echo "=== $SRC"
rm -rf "$SRC"
CORE=$SRC/libexec/git-core PLANTILLA=$SRC/share/git-core/templates
mkdir -p "$SRC/bin" "$CORE/mergetools" "$PLANTILLA/info" "$SRC/licencias"
"$STRIP" -o "$SRC/bin/git" "$OBRA/git/git"
"$STRIP" -o "$CORE/git-remote-https" "$OBRA/git/git-remote-http"
"$STRIP" -o "$CORE/git-sh-i18n--envsubst" "$OBRA/git/git-sh-i18n--envsubst"
for script in "${SCRIPTS[@]}"; do cp "$OBRA/git/$script" "$CORE/"; done
cp "$OBRA"/git/mergetools/{vimdiff,nvimdiff} "$CORE/mergetools/"
cp "$OBRA/git/templates/description" "$PLANTILLA/"
cp "$OBRA/git/templates/info/exclude" "$PLANTILLA/info/"
# Un paquete no lleva enlaces: http:// usa el mismo programa que https://.
printf '#!%s\nexec %s "${0%%/*}/git-remote-https" "$@"\n' "$SHELL_FINAL" "$CARGADOR" > "$CORE/git-remote-http"
# Los lanza por su nombre el otro lado de un clone, fetch o push entre carpetas.
for orden in upload-pack receive-pack; do
    printf '#!%s\nexec git %s "$@"\n' "$SHELL_FINAL" "$orden" > "$SRC/bin/git-$orden"
done
cp "$OBRA/git/COPYING" "$SRC/licencias/git.txt"
cp "$OBRA/curl/COPYING" "$SRC/licencias/curl.txt"
cp "$OBRA/mbedtls/LICENSE" "$SRC/licencias/mbedtls.txt"
cp "$OBRA/zlib/LICENSE" "$SRC/licencias/zlib.txt"
find "$SRC" -type f -exec chmod 644 {} +

if grep -rlaF -e "$OBRA" -e "$HOME" "$SRC"; then
    echo "Esos archivos llevan rutas de este equipo" >&2
    exit 1
fi
[ $DESTINO = pc ] || (cd "$PORT" && find src -type f | sort | xargs sha256sum > SHA256SUMS)
du -sh "$SRC"
