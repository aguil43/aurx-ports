# bash (beta)

GNU bash 5.3, con sus 20 parches oficiales, para Android arm64. La necesitan `claude-code` y `antigravity`; también
sirve sola: `bash` abre una shell con historial y autocompletado, y `bash script.sh` ejecuta scripts que `mksh` no
entiende.

**Beta:** probado en un PC, también el programa de ARM con `qemu`; falta probarlo en la tablet.

## Qué cambia

`parches/android.patch` hace dos cosas:

- **Abre lo que Android no deja ejecutar.** Un programa de la carpeta personal, como el `./a` que deja `gcc`, funciona
  escribiendo `./a`: bash lo abre con `linker64`. Los scripts con `#!/bin/bash`, `#!/usr/bin/env python3` y
  parecidos buscan su intérprete en el `PATH`, porque en Android esas carpetas no existen. Hace falta permiso de
  ejecución (`chmod +x`). El código está en [`tools/ejecutar.h`](../../tools/ejecutar.h).
- **Sabe mover el cursor sin `termcap`,** que Android no trae.

## Límites

- Lo anterior vale para lo que lanza bash; un programa que lance a otro por su cuenta sigue sin poder.
- Sin traducciones ni manual: los mensajes están en inglés; `help` explica las órdenes internas.
- La shell de Terxminator sigue siendo `mksh`.

## Probar y actualizar

```sh
ports/bash/construir.sh --pc     # lo mismo para este Linux, en salida/bash-pc
python3 tools/probar.py bash
ports/bash/construir.sh          # arm64: rehace src/ y SHA256SUMS
```
