# antigravity (beta)

Abre [Antigravity CLI](https://antigravity.google/docs/cli/using) (`agy`), el agente de programación de Google, en
Terxminator. **El paquete no es oficial**, pero el programa sí: Google publica uno para Android, pensado para Termux.

```sh
aurx install bash
aurx install antigravity
agy                     # la primera vez pregunta y lo descarga: 90 MB, y ocupa 290
```

Hace falta una cuenta de Google. Al iniciar sesión, si no se abre el navegador, copia la dirección que muestra.

- `agy update` instala la última versión. No se actualiza solo.
- El programa no viene aquí porque no se puede redistribuir. Se descarga de Google y se compara con la suma que publica;
  si no coincide, no se instala.
- `aurx remove antigravity` no borra lo descargado, en `~/.local/share/antigravity/descargado`, ni tus datos, en `~/.gemini`.

## Qué está probado

En un PC, con el programa de Android y `qemu`: descargarlo, abrir la interfaz hasta el inicio de sesión, y una
conversación con un servidor falso que ejecuta órdenes y lee y escribe archivos. **Falta todo lo que solo se ve en la
tablet:** iniciar sesión, los permisos de Android, la memoria y la velocidad.

## Límites

Android no deja que `agy` se abra a sí mismo ni lo que extrae, y `lib/agy.sh` lo evita: va sin su servidor compartido
(`--no-server`), sin su ripgrep y sin actualizarse. Lo que dependa de eso, como varias sesiones conectadas entre sí o
algunas extensiones, puede no funcionar. Android 12 también cierra procesos si una app abre muchos (unos 32).

## Probar y actualizar

```sh
python3 tools/probar.py antigravity     # solo el script, con un servidor falso
ports/antigravity/construir.sh          # rehace src/ y SHA256SUMS
```
