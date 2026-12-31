#!/usr/bin/env bash
# Compila ssh y ssh-keygen (OpenSSH) para Android arm64 (API 28) con el NDK y deja en src/ lo que instala el port;
# las sumas, en SHA256SUMS.
#
#   ports/openssh/construir.sh          # lo ya hecho se salta
#   ports/openssh/construir.sh --clean  # desde cero
#   ports/openssh/construir.sh --pc     # para probar aquí: lo mismo compilado para este Linux, en salida/openssh-pc/src
#
# Necesita: el NDK del SDK de Android, make, perl, patch, curl y red para bajar el código.
# Zlib y la libcrypto de OpenSSL van dentro de los binarios: de Android solo se usan libc, libm y libdl.
set -euo pipefail

SSH=10.7p2      SSH_SHA=16f91007ae0b9730bafaa2d5f2ecf085e03e815d2c4283c325b4bfbb20d12460
OPENSSL=3.5.10  OPENSSL_SHA=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
ZLIB=1.4        ZLIB_SHA=4f11c512053d7bab8d9e9b89bde3575add3e4c50a383b42ef6cb837035fc5a7c

PORT=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
JOBS=$(nproc)

DESTINO=android CLEAN=
for opcion; do
    case $opcion in
    --pc) DESTINO=pc ;;
    --clean) CLEAN=1 ;;
    *) echo "Uso: construir.sh [--pc] [--clean]" >&2; exit 2 ;;
    esac
done
OBRA=${OBRA:-$PORT/../../salida}/openssh-$DESTINO

LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
[ -x "$LLVM/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
# SOURCE_DATE_EPOCH: OpenSSL guarda dentro la fecha de compilación.
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1767225600

[ -z "$CLEAN" ] || rm -rf "$OBRA"
mkdir -p "$OBRA"
OBRA=$(cd "$OBRA" && pwd)
RAIZ=$OBRA/raiz

# Los archivos de sistema (ssh_config, ssh_known_hosts, openssl.cnf) se buscan en /system/etc, de solo lectura.
if [ $DESTINO = android ]; then
    export PATH=$LLVM:$PATH ANDROID_NDK_ROOT=$NDK
    CC=aarch64-linux-android28-clang AR=llvm-ar RANLIB=llvm-ranlib
    STRIP=$LLVM/llvm-strip SRC=$PORT/src
    PARA_OPENSSL=(android-arm64 -D__ANDROID_API__=28)
    # Al compilar para otro equipo, configure no puede ejecutar sus pruebas. Lo que supone mal para bionic:
    # malloc(0), realloc y calloc(0) sí devuelven un puntero (si no, sustituye las tres funciones por las suyas).
    PARA_CONFIGURE=(--host=aarch64-linux-android ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes
        ac_cv_func_calloc_0_nonnull=yes)
    # bzero está en bionic como función en línea, sin símbolo que configure pueda enlazar.
    PARA_CONFIGURE+=(ac_cv_func_bzero=yes)
    # clang admite el atributo «sentinel»; si no se dice, OpenSSH define __sentinel__ vacío y no compila unistd.h.
    DEFINIR=-DHAVE_ATTRIBUTE__SENTINEL__=1
else
    CC=cc AR=ar RANLIB=ranlib
    STRIP=strip SRC=$OBRA/src
    PARA_OPENSSL=(linux-x86_64)
    PARA_CONFIGURE=() DEFINIR=
fi
OPCIONES="-O2 -fPIC -ffunction-sections -fdata-sections"
# Sin rutas de este equipo dentro de los binarios.
MAPA="-ffile-prefix-map=$OBRA=. -ffile-prefix-map=$NDK=ndk"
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
    (cd "$OBRA/zlib" && CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$OPCIONES $MAPA" ./configure --static --prefix="$RAIZ" &&
        make -j"$JOBS" libz.a && make install)
    listo zlib
fi

if falta openssl; then
    bajar "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL/openssl-$OPENSSL.tar.gz" \
        $OPENSSL_SHA openssl
    # Solo libcrypto. Sin MAPA: OpenSSL guarda sus opciones de compilación dentro de la biblioteca, y compila con
    # rutas relativas. Se quitan protocolos y algoritmos que OpenSSH no usa; quedan RSA, curvas (ECDSA, ECDH y
    # Ed25519), DH, AES, ChaCha20, DES (llaves PEM antiguas y 3des-cbc), SHA y MD5.
    (cd "$OBRA/openssl" && ./Configure "${PARA_OPENSSL[@]}" $OPCIONES \
        --prefix=/system --openssldir=/system/etc/ssl --libdir=lib \
        no-shared no-tests no-apps no-docs no-module no-dso no-engine no-legacy no-autoload-config no-comp \
        no-ssl3 no-tls1 no-tls1_1 no-dtls no-quic no-cmp no-cms no-ct no-ocsp no-ts no-srp no-srtp no-psk \
        no-dsa no-ml-dsa no-ml-kem no-slh-dsa no-sm2 no-sm3 no-sm4 no-aria no-bf no-camellia no-cast no-idea \
        no-md2 no-md4 no-mdc2 no-rc2 no-rc4 no-rc5 no-rmd160 no-seed no-whirlpool no-blake2 &&
        make -j"$JOBS" build_generated && make -j"$JOBS" libcrypto.a &&
        mkdir -p "$RAIZ/lib" "$RAIZ/include" && cp libcrypto.a "$RAIZ/lib/" && cp -r include/openssl "$RAIZ/include/")
    listo openssl
fi

if falta openssh; then
    bajar "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-$SSH.tar.gz" $SSH_SHA openssh
    patch -d "$OBRA/openssh" -p1 --no-backup-if-mismatch < "$PORT/parches/android.patch"
    # Sin PKCS#11 ni llaves FIDO: necesitan ayudantes que aquí no van. GSSAPI y PAM no se activan.
    (cd "$OBRA/openssh" && ./configure "${PARA_CONFIGURE[@]}" CC="$CC" AR="$AR" RANLIB="$RANLIB" \
        CFLAGS="$OPCIONES $MAPA" LDFLAGS="-L$RAIZ/lib $ENLACE" CPPFLAGS="-I$RAIZ/include $DEFINIR" \
        --prefix=/system --sysconfdir=/system/etc/ssh --with-ssl-dir="$RAIZ" --with-zlib="$RAIZ" --with-pie \
        --without-rpath --disable-strip --disable-pkcs11 --disable-security-key)
    # struct dirent de bionic ya reserva sitio para el nombre; configure supone que no.
    sed -i 's|^#define BROKEN_ONE_BYTE_DIRENT_D_NAME 1$|/* #undef BROKEN_ONE_BYTE_DIRENT_D_NAME */|' \
        "$OBRA/openssh/config.h"
    listo openssh
fi

echo "=== compilar ssh y ssh-keygen"
make -C "$OBRA/openssh" -j"$JOBS" ssh ssh-keygen

echo "=== $SRC"
rm -rf "$SRC"
mkdir -p "$SRC/bin" "$SRC/licencias"
for programa in ssh ssh-keygen; do "$STRIP" -o "$SRC/bin/$programa" "$OBRA/openssh/$programa"; done
cp "$OBRA/openssh/LICENCE" "$SRC/licencias/openssh.txt"
cp "$OBRA/openssl/LICENSE.txt" "$SRC/licencias/openssl.txt"
cp "$OBRA/zlib/LICENSE" "$SRC/licencias/zlib.txt"
find "$SRC" -type f -exec chmod 644 {} +

if grep -rlaF -e "$OBRA" -e "$HOME" "$SRC"; then
    echo "Esos archivos llevan rutas de este equipo" >&2
    exit 1
fi
[ $DESTINO = pc ] || (cd "$PORT" && find src -type f | sort | xargs sha256sum > SHA256SUMS)
du -sh "$SRC"
