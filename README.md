# aurx-ports

Repositorio de paquetes («ports») de `aurx`, el gestor de paquetes de
[Terxminator](https://github.com/aguil43/Terxminator), una terminal para tablets Android.

| Port | Qué trae |
|---|---|
| [`mksh-utils`](ports/mksh-utils) | `notas` y `extraer`, dos comandos para la shell local |
| [`mini.nvim`](ports/mini.nvim) | Más de 40 módulos en Lua para Neovim |
| [`juez.nvim`](ports/juez.nvim) | **Beta.** Juez de programación competitiva para Neovim: prueba tu solución con sus casos |
| [`git`](ports/git) | Git 2.98.0 con HTTPS, sin SSH; necesita Terxminator 1.6.0 |
| [`openssh`](ports/openssh) | **Beta.** `ssh` y `ssh-keygen` (OpenSSH 10.7p2), con túneles; necesita Terxminator 1.6.0 |
| [`python`](ports/python) | Python 3.14 con pip, entornos virtuales y pdb; necesita Terxminator 1.6.0 |
| [`gcc`](ports/gcc) | **Beta.** GCC 15.3: C y C++ con `bits/stdc++.h`, y `correr` para probar soluciones; necesita Terxminator 1.6.0 |
| [`bash`](ports/bash) | **Beta.** GNU bash 5.3; la necesitan los dos siguientes; necesita Terxminator 1.6.0 |
| [`claude-code`](ports/claude-code) | **Beta.** Descarga y abre Claude Code, el agente de Anthropic; no es oficial; necesita `bash` |
| [`antigravity`](ports/antigravity) | **Beta.** Descarga y abre Antigravity CLI (`agy`), el agente de Google; necesita `bash` |

```sh
aurx search
aurx install mini.nvim
```

Es el repositorio predeterminado de Terxminator desde la 1.6.0. En la 1.5.0 hay que copiar la llave
([`llaves/aurx-ports.pub`](llaves/aurx-ports.pub)) a `~` y añadir
`--index https://aguil43.github.io/aurx-ports/index.json --key ~/aurx-ports.pub`.

## Qué puede ser un port

- `home_overlay`: scripts, configuración y plugins de Neovim en Lua o Vimscript. Los scripts los ejecuta siempre
  `mksh`, sin sintaxis de bash y con las herramientas de toybox: no hay `curl` ni Python, ni se puede contar con
  que `git` esté instalado. `$0` no es la ruta del script: hay que partir de `$HOME`.
- `native_overlay`: además, programas para arm64 (PIE, API 28), con `min_app` 8 (Terxminator 1.6.0) o más. Se
  abren con el cargador de Android, porque no se pueden ejecutar directamente: un programa que lance a otros del
  paquete necesita un parche. El ejemplo es [`ports/git`](ports/git), con su fuente, parche y script de compilación.
  Los archivos objeto (`.o`) no se admiten sueltos; dentro de una biblioteca `.a`, sí.
  Los paquetes no tienen dependencias: si un port necesita otro, lo dice al ejecutarse, como `claude-code` con `bash`.
  Lo que no se puede redistribuir lo descarga su script, del servidor oficial y comprobando la suma.

```
ports/<nombre>/
  Portfile     descripción, en JSON
  LICENSE      texto de la licencia; se instala con el paquete
  src/         lo que se instala
  pruebas/     *.sh y *.lua; obligatorias si hay comandos
```

```json
{
  "schema": 1,
  "name": "ejemplo",
  "version": "1.0.0",
  "revision": 1,
  "type": "home_overlay",
  "summary": "Una línea para aurx search",
  "license": "MIT",
  "homepage": "https://example.org",
  "min_app": 7,
  "files": [
    { "from": "LICENSE", "to": ".local/share/ejemplo/LICENSE" },
    { "from": "src/ejemplo.sh", "to": ".local/share/ejemplo/ejemplo.sh" },
    { "from": "src/datos/", "to": ".local/share/ejemplo/datos/" }
  ],
  "commands": { "ejemplo": ".local/share/ejemplo/ejemplo.sh" }
}
```

- `to` es relativo a `~`. Con `/` al final en los dos, se instala la carpeta entera.
- `min_app` es el `versionCode` mínimo de Terxminator; 7 es la 1.5.0. `homepage` y `commands` son opcionales.
- Un port sin probar del todo lleva `-alpha` o `-beta` en `version` (`3.14.11-beta`) y lo dice en `summary`.
- Cualquier cambio exige subir `version`, o `revision` si solo cambia el empaquetado.
- No hay dependencias ni scripts de instalación, y dos ports no pueden compartir archivos ni comandos.

De momento no se aceptan ports de otras personas.

## Comprobar un cambio

Con Python 3.12, `dash`, `bash` y `busybox`; si además hay `mksh`, `toybox` y `nvim`, también se usan.

```sh
python3 tools/validar.py           # reglas de la app; no ejecuta nada de los ports
python3 tools/probar.py [port]     # ejecuta sus pruebas
python3 tools/pruebas/pruebas.py   # tests de las herramientas; necesita OpenSSL 3 y git
```

Un port nativo se prueba compilado para el PC (`ports/git/construir.sh --pc`). La CI no compila: se salta esa prueba.

## Cómo se publica

Al llegar un cambio a `main`, [`publicar.yml`](.github/workflows/publicar.yml) valida, empaqueta lo nuevo con el
`serial` siguiente, **espera la aprobación del dueño**, firma, guarda el resultado en la rama `publicado` y lo
despliega en GitHub Pages. Un ZIP publicado no se regenera ni se borra. La configuración está en
[docs/configurar-github.md](docs/configurar-github.md).

La firma demuestra que el índice salió de este repositorio, no que un port sea inofensivo: sus scripts corren con
los permisos de Terxminator.

## Licencia

Las herramientas, [MIT](LICENSE). Cada port tiene la suya en su carpeta.
