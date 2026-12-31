# git

Git 2.98.0 para Android arm64, compilado con `construir.sh`. Los binarios de `src/` están en el repositorio y
`SHA256SUMS` guarda sus sumas: compilar otra vez con el mismo NDK da los mismos archivos.

| Parte | Versión | Para qué |
|---|---|---|
| git | 2.98.0, con `parches/android.patch` | |
| curl | 8.24.0 | HTTP y HTTPS |
| mbedTLS | 4.3.0 | TLS, con los certificados de Android |
| zlib | 1.4 | Compresión |

## Cómo se ejecuta

Android no deja ejecutar archivos de la carpeta de datos, pero sí abrirlos con `/system/bin/linker64`. Lo hacen el
lanzador de `aurx` (Terxminator 1.6.0 o posterior) con `git`, y el parche con lo que git lanza por su cuenta: los
programas de `libexec/git-core` y los ganchos que empiecen por `#!…/sh`. Depende de que Android lo siga permitiendo.

## Límites

- **Sin SSH:** no hay programa `ssh`; `git@github.com:…` no funciona. Usar `https://` y un token.
- **Sin Perl ni Python:** faltan `send-email`, `svn`, `filter-branch`, `request-pull` y similares.
- Sin manuales: `git <orden> -h` muestra las opciones. El paginador es `more`.
- Los ganchos en bash, Python u otro lenguaje no se ejecutan.
- Trae las herramientas de `mergetool` para Neovim: `git config --global merge.tool nvimdiff`.

## Probar y actualizar

```sh
ports/git/construir.sh --pc     # lo mismo para este Linux, en salida/git-pc
python3 tools/probar.py git
ports/git/construir.sh          # arm64: rehace src/ y SHA256SUMS
```

Para actualizar, cambiar versiones y sumas en `construir.sh`, comprobar que el parche sigue entrando, y subir
`version` en el Portfile. **Vigilar los avisos de seguridad de git, curl y mbedTLS**: aquí no se actualizan solos.
