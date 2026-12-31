# python (beta)

Python 3.14 para Android arm64, con `pip`, entornos virtuales y `pdb`. Es la compilación de
[python.org](https://www.python.org/downloads/android/), a la que `construir.sh` añade lo que le falta para usarse en
una terminal. Lo que se instala está en `src/`, y `SHA256SUMS` guarda sus sumas.

| Añadido | Para qué |
|---|---|
| `c/python3.c` | El programa `python3`: el de python.org solo trae la biblioteca, para usarla dentro de una app |
| `lib/_terxminator.py` | Lanzar programas desde Python y usar los certificados de Android |
| `lib/readline.py` | Flechas, historial y tabulador en `pdb` e `input()` |
| `parches/android.patch` | Conecta lo anterior con `subprocess`, `ssl` y `venv` |

## Usar

```sh
python programa.py
python -m pdb programa.py       # depurar; dentro, «h» muestra la ayuda. También sirve breakpoint() en el código
pip install requests            # va a ~/.local/lib/python3.14
python -m venv .venv && . .venv/bin/activate
```

- **Los programas que instala pip se abren con `python -m`**: `python -m pytest`, no `pytest`. Android no deja ejecutar
  archivos de la carpeta personal. Desde Python (`subprocess`) sí funcionan por su nombre.
- **Un entorno virtual se usa activado**, o llamando a su `python` desde la shell o desde Python. Otro programa que
  abra `.venv/bin/python` sin activarlo, como Neovim, usaría el Python general: hay que activarlo antes de abrirlo.

## Límites

- **Sin compilador:** `pip` instala paquetes escritos en Python y los que publican una versión para Android, como NumPy.
  En diciembre de 2026 no la tienen pandas, Pillow, cryptography, lxml, pydantic ni ruff.
- **Sin `multiprocessing` ni `ProcessPoolExecutor`:** Android no tiene los semáforos que necesitan. `threading`,
  `ThreadPoolExecutor`, `asyncio` y `subprocess` funcionan.
- Sin `tkinter`, IDLE ni `curses`.
- `zoneinfo` necesita `pip install tzdata`.
- `os.exec*` no puede abrir archivos de la carpeta personal; `subprocess` sí.
- Al desinstalarlo quedan los `__pycache__` que crea Python: `rm -r ~/.local/share/python`. Lo instalado con pip sigue en
  `~/.local/lib/python3.14`.

## Probar y actualizar

```sh
ports/python/construir.sh --pc     # con un Python para este Linux, en salida/python-pc
python3 tools/probar.py python
ports/python/construir.sh          # arm64: rehace src/ y SHA256SUMS
```

Para actualizar, cambiar la versión y las sumas en `construir.sh`, comprobar que el parche sigue entrando, y subir
`version` en el Portfile. **Vigilar los avisos de seguridad de Python y OpenSSL**: aquí no se actualizan solos.
