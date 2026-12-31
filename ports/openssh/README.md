# openssh (beta)

`ssh` y `ssh-keygen` de OpenSSH 10.7p2 para Android arm64, compilados con `construir.sh`. Los binarios de `src/`
están en el repositorio y `SHA256SUMS` guarda sus sumas: compilar otra vez con el mismo NDK da los mismos archivos.

| Parte | Versión | Para qué |
|---|---|---|
| OpenSSH | 10.7p2, con `parches/android.patch` | |
| OpenSSL | 3.5.10, solo libcrypto | Criptografía |
| zlib | 1.4 | Compresión |

**Beta:** probado en un PC; falta probarlo en la tablet.

## Cómo se ejecuta

Android no deja ejecutar archivos de la carpeta de datos, pero sí abrirlos con `/system/bin/linker64`. Lo hace el
lanzador de `aurx` (Terxminator 1.6.0 o posterior) con `ssh` y `ssh-keygen`. Depende de que Android lo siga
permitiendo. La configuración, las llaves y `known_hosts` están en `$HOME/.ssh`.

## Uso

```sh
ssh-keygen -t ed25519                      # crea ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub                  # para añadir en el servidor, a ~/.ssh/authorized_keys
ssh usuario@servidor

ssh -N -L 8080:localhost:80 usuario@servidor    # el puerto 8080 de la tablet lleva al 80 del servidor
ssh -N -R 9000:localhost:3000 usuario@servidor  # el 9000 del servidor lleva al 3000 de la tablet
ssh -N -D 1080 usuario@servidor                 # proxy SOCKS en el puerto 1080 de la tablet
ssh -J usuario@salto usuario@destino            # pasando por otro equipo
```

## Límites

- **Hay que indicar el usuario** (`usuario@servidor` o `User` en `~/.ssh/config`): el de la app no sirve.
- En la tablet solo se puede escuchar en puertos desde 1024.
- Las llaves que Terxminator usa en sus conexiones no se ven desde la shell: hay que crear otra con `ssh-keygen`.
- **Sin `scp`, `sftp` ni `ssh-agent`.** Sin llaves FIDO, PKCS#11 ni GSSAPI.
- Un túnel dura lo que dure su ventana. Mejor sin `-f`: en segundo plano no tiene ventana que lo mantenga ni que lo cierre.
- `VerifyHostKeyDNS` no funciona (la llave se comprueba con `known_hosts`), ni `ControlMaster`: Android no deja
  crear los enlaces que necesita.

## Probar y actualizar

```sh
ports/openssh/construir.sh --pc     # lo mismo para este Linux, en salida/openssh-pc
python3 tools/probar.py openssh     # usa /usr/sbin/sshd, sin root y solo en 127.0.0.1
ports/openssh/construir.sh          # arm64: rehace src/ y SHA256SUMS
```

Para actualizar, cambiar versiones y sumas en `construir.sh`, comprobar que el parche sigue entrando, revisar lo que
`configure` supone al compilar para otro equipo y subir `version` en el Portfile. **Vigilar los avisos de seguridad
de OpenSSH, OpenSSL y zlib**: aquí no se actualizan solos.
