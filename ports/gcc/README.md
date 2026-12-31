# gcc (beta)

GCC 15.3 para Android arm64, con C, C++ y binutils. Pensado para practicar programación competitiva: trae
`bits/stdc++.h`, las estructuras de `pb_ds` y todos los estándares hasta C++23. Por defecto usa C++17.

## Usar

```sh
correr a.cpp < 1.txt            # compila si cambió, y ejecuta
CXXFLAGS="-std=c++20 -O2 -DLOCAL" correr a.cpp

g++ -std=c++20 -O2 -o a a.cpp   # o por pasos
correr ./a < 1.txt
```

**`./a` da «Permission denied»**: Android no deja ejecutar los programas de la carpeta personal. `correr` los abre con
`/system/bin/linker64`, que sí puede.

## Diferencias con un juez

- **Es ARM, no x86:** `#pragma GCC target("avx2,popcnt…")` e `immintrin.h` no compilan. Protégelos con `#ifdef __x86_64__`.
- **`char` no tiene signo:** `char c = -1; if (c < 0)` es falso aquí. Con `-fsigned-char` se comporta como en el juez.
- **`long double` tiene 128 bits** y es más lento; en x86 son 80.
- **Sin `-static` ni bibliotecas compartidas (`-shared`) en C++:** no enlazan. `libstdc++` va siempre dentro de cada
  programa.
- **Sin `-fsanitize=address` ni `undefined`.** Para buscar errores: `-g -D_GLIBCXX_DEBUG -Wall -Wextra`, o
  `-fsanitize=undefined -fsanitize-trap=undefined`, que termina el programa sin explicar dónde.
- No están `gdb`, `make` ni OpenMP.

## Cómo está hecho

`construir.sh` hace dos compiladores: uno para el PC, con el que se compilan `libgcc` y `libstdc++`, y el que se instala.
`parches/gcc.patch` añade Android arm64 a GCC, que no lo conoce, y abre `cc1plus`, `as` y `ld` con `linker64`. Las
cabeceras y bibliotecas del sistema son las del NDK, para Android 9 (API 28) o posterior. `SHA256SUMS` guarda las sumas.

```sh
ports/gcc/construir.sh --pc     # el compilador para este Linux, en salida/gcc-pc
python3 tools/probar.py gcc
ports/gcc/construir.sh          # arm64: rehace src/ y SHA256SUMS
```
