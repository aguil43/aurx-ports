# claude-code (beta)

Abre [Claude Code](https://code.claude.com/docs), el agente de programación de Anthropic, en Terxminator. **No es
oficial**, y Anthropic no publica Claude Code para Android: puede dejar de funcionar con cualquier versión nueva.

```sh
aurx install bash
aurx install claude-code
claude                  # la primera vez pregunta y lo descarga: 165 MB, y ocupa 342
```

Al iniciar sesión muestra una dirección: se abre en el navegador, y el código que da se pega en la terminal. Hace falta
una cuenta de Claude con suscripción o de la API. `git` y los demás ports se usan con normalidad.

- `claude update` instala la última versión, y `claude update 2.1.358` esa; así se vuelve atrás si una falla.
- El programa no viene aquí porque no se puede redistribuir. Se descarga de npm y se compara con la suma que publica
  Anthropic en `downloads.claude.ai`; si no coincide, no se instala.
- `aurx remove claude-code` no borra lo descargado, en `~/.local/share/claude-code/descargado`, ni tus datos, en `~/.claude`.

## Cómo funciona

Claude Code es un programa de Linux para arm64 con otra libc (musl), que `linker64` no sabe abrir. No se modifica:

- **`lib/cargador`** lo mapea en memoria, como haría el kernel, y le da la musl de este paquete.
- **La musl** (`c/aurx.c` y `parches/musl.patch`) resuelve lo que Android hace distinto: abre los programas de la
  carpeta personal con `linker64`, pregunta los nombres al DNS de Android (con su VPN) y convierte en un error normal
  las llamadas al sistema que Android prohíbe, en vez de cerrar el programa.
- **`bash`** es otro port: Claude Code no admite `mksh`.

## Qué está probado

En un PC, con los programas de ARM y `qemu`: descargar, abrir la interfaz hasta el inicio de sesión, y una
conversación con un servidor falso que usa `Bash`, `Read`, `Write` y `Edit`, y las búsquedas. **Falta todo lo que solo
se ve en la tablet:** iniciar sesión, los permisos de Android, la memoria y la velocidad.

## Límites

- Un servidor MCP, un gancho o una extensión que descargue sus propios programas puede no funcionar.
- Android 12 cierra procesos si una app abre muchos (unos 32): conviene no lanzar muchos agentes a la vez.
- Sin actualización automática, sin aislamiento (`/sandbox`) y sin abrir el navegador por su cuenta.

Si no abre, el mensaje de `claude --version` y el de `claude --debug` dicen por dónde seguir.

## Probar y actualizar

```sh
python3 tools/probar.py claude-code     # solo el script, con un servidor falso
ports/claude-code/construir.sh          # rehace src/ y SHA256SUMS
```

`construir.sh --qemu` hace una copia que abre los programas con `qemu`, para probarla en el PC; `c/prueba.c` comprueba
el DNS y las llamadas prohibidas. Al probar una versión nueva, cambiar `PROBADA` en `lib/claude.sh`.
