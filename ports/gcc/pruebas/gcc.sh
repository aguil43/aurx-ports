# Con el compilador para este equipo de «construir.sh --pc»: compila para Android, así que lo compilado no se ejecuta.
fallo() { echo "$*" >&2; exit 1; }
prueba() { # descripción orden...
    que=$1
    shift
    salida=$("$@" 2>&1) || fallo "$que: $salida"
}
elf() { # archivo: PIE de arm64 que abre linker64
    [ "$(od -An -tx1 -j16 -N4 "$1" | tr -d ' \n')" = 0300b700 ] || fallo "$1 no es un PIE de arm64"
}

cat > a.cpp <<'FIN'
#include <bits/stdc++.h>
#include <ext/pb_ds/assoc_container.hpp>
#include <ext/pb_ds/tree_policy.hpp>
using namespace std;
using namespace __gnu_pbds;
template <class T> using ordenado = tree<T, null_type, less<T>, rb_tree_tag, tree_order_statistics_node_update>;
int main() {
    ios::sync_with_stdio(false);
    cin.tie(nullptr);
    ordenado<long long> s;
    for (long long x; cin >> x;) s.insert(x);
    cout << s.order_of_key(5) << ' ' << fixed << setprecision(3) << sqrtl(2.0L) << '\n';
    mt19937_64 azar(chrono::steady_clock::now().time_since_epoch().count());
    __int128 grande = azar();
    try { throw runtime_error("hola"); } catch (const exception &e) { cout << e.what() << (grande > 0) << '\n'; }
}
FIN
for estandar in 11 14 17 20 23; do prueba "c++$estandar" g++ -std=c++$estandar -O2 -o a a.cpp; done
elf a
prueba "sin optimizar" g++ -g -O0 -D_GLIBCXX_DEBUG -Wall -Wextra -Werror -o depura a.cpp
cat > hilos.cpp <<'FIN'
#include <future>
#include <iostream>
#include <thread>
thread_local int mio = 3;
int main() { std::thread t([] { mio++; }); t.join(); std::cout << std::async([] { return mio; }).get(); }
FIN
prueba hilos g++ -pthread -o hilos hilos.cpp
cat > b.c <<'FIN'
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <sys/resource.h>
int main(int argc, char **argv) { double x = atof(argv[argc - 1]); printf("%.3f\n", sqrt(x)); return 0; }
FIN
prueba "gcc -lm" gcc -std=c11 -O2 -Wall -Werror -o b b.c -lm -lpthread
elf b
prueba "gcc -Ofast" gcc -Ofast -o rapido b.c -lm
prueba "biblioteca compartida" gcc -shared -fPIC -o libb.so b.c -lm
elf libb.so
prueba ensamblar gcc -c b.c
prueba ar "$HOME/.local/bin/ar" rcs libb.a b.o
prueba "enlazar un .a" g++ -o c libb.a

echo 'int main() { return x; }' > mal.cpp
g++ -o mal mal.cpp 2> errores && fallo "un error de compilación no se nota"
grep -q "mal.cpp:1:21: error: 'x' was not declared" errores || fallo "error: $(cat errores)"
echo 'int f(); int main() { return f(); }' > mal2.cpp
g++ -o mal mal2.cpp 2> errores && fallo "un error de enlace no se nota"
grep -q "undefined reference to .f()" errores || fallo "enlace: $(cat errores)"

# correr, con otro programa en lugar de linker64: dice cómo lo llaman.
printf '#!/bin/sh\necho "$@"\ncat\n' > abre
chmod +x abre
export CORRER_CON="$HOME/abre"
rm -f a
[ "$(echo entrada | correr a.cpp 1 'dos tres')" = "$(printf '%s 1 dos tres\nentrada' "$(realpath .)/a")" ] || fallo correr
touch -d '2000-01-01' a.cpp
mv a.cpp quieto
cp -p quieto a.cpp
echo no > a
[ "$(correr a.cpp < /dev/null)" = "$(realpath .)/a" ] || fallo "correr de nuevo"
[ "$(cat a)" = no ] || fallo "correr compila sin que haya cambios"
rm a
CXXFLAGS='-std=c++20 -DX=3' correr a.cpp < /dev/null > /dev/null || fallo "CXXFLAGS"
elf a
correr mal.cpp 2> /dev/null && fallo "correr no avisa de que no compila"
correr nada.cpp 2> /dev/null && fallo "correr no avisa de que no existe"
true
