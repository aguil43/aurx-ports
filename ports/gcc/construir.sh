#!/usr/bin/env bash
# Compila GCC (C y C++) y binutils para Android arm64 (API 28) y deja en src/ lo que instala el port; las sumas, en
# SHA256SUMS. Son dos compiladores: uno que corre en este equipo, con el que se hacen libgcc y libstdc++, y el
# definitivo, que corre en Android. Cada paso que acaba bien no se repite.
#
#   ports/gcc/construir.sh          # todo
#   ports/gcc/construir.sh --clean  # desde cero
#   ports/gcc/construir.sh --pc     # solo el de este equipo, para las pruebas, en salida/gcc-pc/src
#
# Necesita: el NDK del SDK de Android, g++, make y curl.
set -euo pipefail

GCC=15.3.0      GCC_SHA=fa59c1beef8995f27c4d71c1df227587189315d3e6faff1bb4306e61b0c530eb
BINUTILS=2.46.1 BINUTILS_SHA=e127a709cba24c76de8936cb7083dd768f28cd37eb010492e2f19b71eb1294e4
GMP=6.3.0       GMP_SHA=a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
MPFR=4.2.2      MPFR_SHA=b67ba0383ef7e8a8563734e2e889ef5ec3c3b898a01d00fa0a6869ad81c6ce01
MPC=1.4.1       MPC_SHA=91204cd32f164bd3b7c992d4a6a8ce6519511aadab30f78b6982d0bf8d73e931

PORT=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/28.2.13676358}
LLVM=$NDK/toolchains/llvm/prebuilt/linux-x86_64
JOBS=${JOBS:-$(nproc)}
T=aarch64-linux-android
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1

SALIDA=$PORT/../../salida
mkdir -p "$SALIDA"
SALIDA=$(cd "$SALIDA" && pwd)
OBRA=${OBRA:-$SALIDA/gcc}
PC=
for opcion; do
    case $opcion in
    --pc) PC=1 ;;
    --clean) rm -rf "$OBRA/src" "$OBRA"/obra-* "$OBRA/cross" "$OBRA/sysroot" "$OBRA/final" "$OBRA"/.*.hecho ;;
    *) echo "Uso: construir.sh [--pc] [--clean]" >&2; exit 2 ;;
    esac
done
[ -x "$LLVM/bin/clang" ] || { echo "No encuentro el NDK en $NDK" >&2; exit 1; }
mkdir -p "$OBRA/bajado"
CROSS=$OBRA/cross SYSROOT=$OBRA/sysroot FINAL=$OBRA/final

paso() { # nombre función: la ejecuta si no está hecha; el detalle va a salida/gcc/<nombre>.log
    [ ! -f "$OBRA/.$1.hecho" ] || return 0
    echo "=== $1 $(date +%T)"
    # Dentro de un «if», set -e no funcionaría en la función.
    local estado
    set +e
    (set -e; "$2") > "$OBRA/$1.log" 2>&1 < /dev/null
    estado=$?
    set -e
    if [ $estado != 0 ]; then
        tail -n 40 "$OBRA/$1.log" >&2
        exit 1
    fi
    touch "$OBRA/.$1.hecho"
}

fuentes() {
    rm -rf "$OBRA/src"
    mkdir "$OBRA/src"
    while read -r ruta suma; do
        archivo=$OBRA/bajado/${ruta##*/}
        [ -f "$archivo" ] || curl -sfL -o "$archivo" "https://ftp.gnu.org/gnu/$ruta"
        echo "$suma  $archivo" | sha256sum -c --quiet -
        tar xf "$archivo" -C "$OBRA/src"
    done <<FIN
gcc/gcc-$GCC/gcc-$GCC.tar.xz $GCC_SHA
binutils/binutils-$BINUTILS.tar.xz $BINUTILS_SHA
gmp/gmp-$GMP.tar.xz $GMP_SHA
mpfr/mpfr-$MPFR.tar.xz $MPFR_SHA
mpc/mpc-$MPC.tar.xz $MPC_SHA
FIN
    mv "$OBRA/src/gcc-$GCC" "$OBRA/src/gcc"
    mv "$OBRA/src/binutils-$BINUTILS" "$OBRA/src/binutils"
    ln -s "../gmp-$GMP" "$OBRA/src/gcc/gmp"
    ln -s "../mpfr-$MPFR" "$OBRA/src/gcc/mpfr"
    ln -s "../mpc-$MPC" "$OBRA/src/gcc/mpc"
    patch -d "$OBRA/src/gcc" -p1 < "$PORT/parches/gcc.patch"
}

# Las cabeceras y bibliotecas de Android que usa un programa de consola.
sysroot() {
    local inc=$LLVM/sysroot/usr/include lib=$LLVM/sysroot/usr/lib/$T
    rm -rf "$SYSROOT"
    mkdir -p "$SYSROOT/usr/lib" "$SYSROOT/usr/include/android"
    cp "$inc"/*.h "$SYSROOT/usr/include/"
    (cd "$SYSROOT/usr/include" && rm -f jni.h uconfig_local.h zlib.h zconf.h)
    cp -r "$inc"/{arpa,asm-generic,bits,linux,misc,mtd,net,netinet,netpacket,sys} "$inc/$T/asm" "$SYSROOT/usr/include/"
    cp "$inc"/android/{api-level,versioning,fdsan,dlext,log,ndk-version,set_abort_message,legacy_*_inlines}*.h \
        "$SYSROOT/usr/include/android/"
    cp "$lib"/28/{crtbegin_dynamic,crtbegin_so,crtend_android,crtend_so}.o "$lib"/28/lib{c,m,dl,log}.so "$SYSROOT/usr/lib/"
    # Llevan información de depuración comprimida con zstd, que este binutils no lee.
    "$LLVM/bin/llvm-strip" --strip-debug "$SYSROOT"/usr/lib/*.{o,so}
    # Lo que solo entiende clang: si un puntero puede ser nulo, desde qué Android existe cada función y FORTIFY.
    sed -i '0,/^#pragma once$/s//&\n\n#if !defined(__clang__)\n#define _Nonnull\n#define _Nullable\n#define _Null_unspecified\n#endif/
        s/^#  if !defined(__clang_analyzer__)$/#  if defined(__clang__) \&\& !defined(__clang_analyzer__)/' \
        "$SYSROOT/usr/include/sys/cdefs.h"
    sed -i 's/^#if defined(__ANDROID_UNAVAILABLE_SYMBOLS_ARE_WEAK__)$/#if !defined(__clang__)\n#define __BIONIC_AVAILABILITY(...)\n#define __BIONIC_AVAILABILITY_GUARD(api_level) (__ANDROID_MIN_SDK_VERSION__ >= (api_level))\n#elif defined(__ANDROID_UNAVAILABLE_SYMBOLS_ARE_WEAK__)/' \
        "$SYSROOT/usr/include/android/versioning.h"
    # Y las funciones sobrecargadas en C, o que libstdc++ ya da a su manera.
    sed -i 's/^#if !defined(BIONIC_IOCTL_NO_SIGNEDNESS_OVERLOAD)$/#if defined(__clang__) \&\& !defined(BIONIC_IOCTL_NO_SIGNEDNESS_OVERLOAD)/' \
        "$SYSROOT/usr/include/bits/ioctl.h"
    sed -i '/^\/\* Const-correct overloads/,$ s/^#if defined(__cplusplus)$/#if defined(__cplusplus) \&\& defined(__clang__)/' \
        "$SYSROOT/usr/include/string.h"
    sed -i 's/__strftimelike(2) __RENAME(strptime);$/__RENAME(strptime) __strftimelike(2);/' "$SYSROOT/usr/include/time.h"
    # Si el NDK cambia y algo de esto ya no entra, que se note aquí.
    [ "$(cat "$SYSROOT"/usr/include/{sys/cdefs,android/versioning,bits/ioctl,string}.h | grep -c '^#.*defined(__clang__)')" = 5 ]
    grep -q '__RENAME(strptime) __strftimelike' "$SYSROOT/usr/include/time.h"
    # aurx solo instala programas completos, no archivos .o: cada uno va dentro de una biblioteca.
    for objeto in "$SYSROOT"/usr/lib/*.o; do
        "$LLVM/bin/llvm-ar" rcD "${objeto%.o}.a" "$objeto"
        rm "$objeto"
    done
    # Aquí los hilos van en libc, pero muchos programas piden estas bibliotecas.
    for nombre in pthread rt; do "$LLVM/bin/llvm-ar" rcD "$SYSROOT/usr/lib/lib$nombre.a"; done
}

COMUNES=(--target=$T --disable-nls --disable-werror)
DE_GCC=(--enable-languages=c,c++ --enable-default-pie --enable-host-pie --disable-shared --disable-multilib
    --disable-bootstrap --disable-tls --disable-lto --disable-plugin --disable-libsanitizer --disable-libgomp
    --disable-libatomic --disable-libitm --disable-libquadmath --disable-libvtv --disable-libssp --disable-libstdcxx-pch
    --disable-fixincludes --enable-threads=posix --enable-checking=release --with-gnu-as --with-gnu-ld --without-isl --without-zstd
    --with-pkgversion=aurx-ports)
DE_BINUTILS=(--disable-gdb --disable-gdbserver --disable-gprof --disable-gprofng --disable-sim --disable-plugins
    --disable-shared --enable-deterministic-archives --without-zstd --without-debuginfod --disable-libctf)

obra() { rm -rf "$OBRA/obra-$1"; mkdir "$OBRA/obra-$1"; cd "$OBRA/obra-$1"; }
SIN_DOC=(MAKEINFO=true)

binutils_pc() {
    obra binutils-pc
    CFLAGS=-O1 CXXFLAGS=-O1 ../src/binutils/configure "${COMUNES[@]}" "${DE_BINUTILS[@]}" --prefix="$CROSS" --with-sysroot="$SYSROOT"
    make -j"$JOBS" "${SIN_DOC[@]}"
    make install-strip "${SIN_DOC[@]}"
}

gcc_pc() {
    obra gcc-pc
    export PATH=$CROSS/bin:$PATH
    export CFLAGS="-O1 -DAURX_PC" CXXFLAGS="-O1 -DAURX_PC"
    # Las bibliotecas acaban en la tablet: optimizadas y sin rutas de este equipo.
    export CFLAGS_FOR_TARGET="-O2 -ffile-prefix-map=$OBRA=." CXXFLAGS_FOR_TARGET="-O2 -ffile-prefix-map=$OBRA=."
    ../src/gcc/configure "${COMUNES[@]}" "${DE_GCC[@]}" --prefix="$CROSS" --with-sysroot="$SYSROOT"
    make -j"$JOBS" "${SIN_DOC[@]}" all-gcc
    make "${SIN_DOC[@]}" install-strip-gcc
}

bibliotecas() {
    cd "$OBRA/obra-gcc-pc"
    export PATH=$CROSS/bin:$PATH
    make -j"$JOBS" "${SIN_DOC[@]}" all-target-libgcc
    make "${SIN_DOC[@]}" install-target-libgcc
    make -j"$JOBS" "${SIN_DOC[@]}" all-target-libstdc++-v3
    make "${SIN_DOC[@]}" install-target-libstdc++-v3
}

para_android() {
    export PATH=$CROSS/bin:$PATH
    export CC="$LLVM/bin/aarch64-linux-android28-clang" CXX="$LLVM/bin/aarch64-linux-android28-clang++"
    export AR=$LLVM/bin/llvm-ar RANLIB=$LLVM/bin/llvm-ranlib STRIP=$LLVM/bin/llvm-strip NM=$LLVM/bin/llvm-nm
    export CFLAGS="-O2 -ffunction-sections -fdata-sections -ffile-prefix-map=$OBRA=." CXXFLAGS
    CXXFLAGS=$CFLAGS
    export LDFLAGS="-static-libstdc++ -Wl,--gc-sections -Wl,-z,max-page-size=16384"
    export CC_FOR_BUILD=gcc CXX_FOR_BUILD=g++ CFLAGS_FOR_BUILD=-O1 CXXFLAGS_FOR_BUILD=-O1 LDFLAGS_FOR_BUILD=
}

binutils_android() {
    obra binutils-android
    para_android
    ../src/binutils/configure "${COMUNES[@]}" "${DE_BINUTILS[@]}" --build=x86_64-pc-linux-gnu --host=$T --prefix=/gcc \
        --with-sysroot=/gcc/sysroot
    make -j"$JOBS" "${SIN_DOC[@]}"
    make "${SIN_DOC[@]}" DESTDIR="$FINAL" install-strip
}

gcc_android() {
    obra gcc-android
    para_android
    ../src/gcc/configure "${COMUNES[@]}" "${DE_GCC[@]}" --build=x86_64-pc-linux-gnu --host=$T --prefix=/gcc \
        --with-sysroot=/gcc/sysroot --with-build-sysroot="$SYSROOT"
    # «gcc -v» enseña las opciones de configure: sin las rutas de este equipo.
    make -j"$JOBS" "${SIN_DOC[@]}" configure-gcc
    sed -i "s|$OBRA|.|g" gcc/configargs.h
    make -j"$JOBS" "${SIN_DOC[@]}" all-gcc
    make "${SIN_DOC[@]}" DESTDIR="$FINAL" install-strip-gcc
}

montar() { # programas destino strip prefijo-de-los-programas carpeta-de-las-cabeceras-de-C++
    local de=$1 a=$2 strip=$3 version
    version=$GCC
    rm -rf "$a"
    mkdir -p "$a/bin" "$a/$T/bin" "$a/$T/lib" "$a/$5" "$a/lib/gcc/$T" "$a/libexec/gcc/$T/$version" "$a/licencias"
    for nombre in gcc g++; do cp "$de/bin/${4}$nombre" "$a/bin/$nombre"; done
    for nombre in cc1 cc1plus collect2; do cp "$de/libexec/gcc/$T/$version/$nombre" "$a/libexec/gcc/$T/$version/"; done
    for nombre in as ld ar; do cp "$de/bin/${4}$nombre" "$a/$T/bin/$nombre"; done
    for programa in "$a"/bin/* "$a/$T"/bin/* "$a/libexec/gcc/$T/$version"/*; do "$strip" "$programa"; done
    # Lo que se enlaza con cada programa es lo mismo en los dos.
    cp -r "$CROSS/lib/gcc/$T/$version" "$a/lib/gcc/$T/"
    (cd "$a/lib/gcc/$T/$version" && rm -rf plugin install-tools include-fixed crtbegin*.o crtend*.o libgcov.a)
    cp -r "$CROSS/$T/include/c++/$version" "$a/$5/"
    cp "$CROSS/$T"/lib64/{libstdc++,libsupc++,libstdc++exp}.a "$a/$T/lib/"
    (cd "$a/lib/gcc/$T/$version" && "$LLVM/bin/llvm-ar" rcD crtfastmath.a crtfastmath.o && rm crtfastmath.o)
    "$CROSS/bin/$T-strip" --strip-debug --enable-deterministic-archives "$a/$T"/lib/*.a "$a/lib/gcc/$T/$version"/*.a
    cp -r "$SYSROOT" "$a/sysroot"
    cp "$OBRA/src/gcc"/{COPYING3,COPYING3.LIB,COPYING.RUNTIME} "$a/licencias/"
    cp "$LLVM/sysroot/NOTICE" "$a/licencias/bionic.txt" 2> /dev/null || cp "$NDK/NOTICE.toolchain" "$a/licencias/bionic.txt"
    find "$a" -type f -exec chmod 644 {} +
    if [ -z "$PC" ] && grep -rlaF -e "$OBRA" -e "$HOME" "$a"; then
        echo "Esos archivos llevan rutas de este equipo" >&2
        exit 1
    fi
    du -sh "$a"
}

paso fuentes fuentes
paso sysroot sysroot
paso binutils-pc binutils_pc
paso gcc-pc gcc_pc
paso bibliotecas bibliotecas
if [ -n "$PC" ]; then
    montar "$CROSS" "$SALIDA/gcc-pc/src" strip $T- $T/include/c++
    exit
fi
paso binutils-android binutils_android
paso gcc-android gcc_android
montar "$FINAL/gcc" "$PORT/src" "$LLVM/bin/llvm-strip" "" include/c++
cd "$PORT"
find src -type f | sort | xargs -d '\n' sha256sum > SHA256SUMS
