# Con los programas de «construir.sh --pc»: ninguno tiene permiso de ejecución, como en la tablet.
# El servidor es el sshd del sistema, sin root y solo en 127.0.0.1; los extremos de los túneles, python3.

# Una carpeta personal propia: nada de aquí debe tocar la de quien ejecuta las pruebas.
base=$(mktemp -d "${TMPDIR:-/tmp}/openssh.XXXXXX") || exit 1
export HOME="$base/home"
unset SSH_AUTH_SOCK SSH_ASKPASS SSH_ASKPASS_REQUIRE DISPLAY WAYLAND_DISPLAY
pids=
limpiar() {
    for p in $pids; do kill "$p" 2>/dev/null; done
    rm -rf "$base"
}
trap limpiar EXIT
trap 'exit 1' HUP INT TERM
umask 077
mkdir -p "$HOME"

fallo() { echo "$*" >&2; exit 1; }
tiene() { # texto trozo descripción
    case $1 in
    *"$2"*) ;;
    *) fallo "$3: falta «$2» en: $1" ;;
    esac
}

# Antes que nada: los programas deben usar $HOME y no la carpeta de passwd.
mkdir "$HOME/.ssh"
printf 'Include extra\nHost marca\n  Port 4242\n' > "$HOME/.ssh/config"
printf 'Host marca\n  User deextra\n' > "$HOME/.ssh/extra"
salida=$(ssh -G marca 2>&1)
case $salida in
*"port 4242"*) ;;
*) fallo "ssh no lee \$HOME/.ssh/config; no se sigue: $salida" ;;
esac
tiene "$salida" "user deextra" "Include desde ~/.ssh"
tiene "$(ssh -G -o 'ControlPath=%d/c' marca 2>&1)" "controlpath $HOME/c" "%d"
rm -rf "$HOME/.ssh"

tiene "$(ssh -V 2>&1)" "OpenSSH_10.7p2, OpenSSL 3.5.10" versión
tiene "$(ssh -Q key 2>&1)" ssh-ed25519 "ssh -Q"

# Con Enter en la pregunta: la ruta por defecto, que también crea ~/.ssh.
for tipo in ed25519 rsa ecdsa; do
    salida=$(echo | ssh-keygen -q -t $tipo -N '' -C prueba 2>&1) || fallo "ssh-keygen $tipo: $salida"
    [ -f "$HOME/.ssh/id_$tipo" ] && [ -f "$HOME/.ssh/id_$tipo.pub" ] || fallo "$tipo no quedó en ~/.ssh: $salida"
    tiene "$(ssh-keygen -l -f "$HOME/.ssh/id_$tipo.pub" 2>&1)" SHA256: "huella de $tipo"
done
ssh-keygen -q -t ed25519 -N 'frase de paso' -f "$HOME/.ssh/con_frase" || fallo "llave con contraseña"
tiene "$(ssh-keygen -y -P 'frase de paso' -f "$HOME/.ssh/con_frase" 2>&1)" ssh-ed25519 "abrir la llave con contraseña"

if [ ! -x /usr/sbin/sshd ]; then
    echo "No hay /usr/sbin/sshd: se saltan las pruebas de conexión"
    exit 0
fi

puerto() { echo $((20000 + $(od -An -N2 -tu2 /dev/urandom) % 20000)); }

servidor() { # nombre; deja el puerto en $puerto_servidor
    ssh-keygen -q -t ed25519 -N '' -f "$base/$1" || fallo "llave del host $1"
    for intento in 1 2 3 4 5 6 7 8; do
        puerto_servidor=$(puerto)
        printf '%s\n' "Port $puerto_servidor" "ListenAddress 127.0.0.1" "HostKey $base/$1" \
            "AuthorizedKeysFile $base/autorizadas" "PidFile $base/$1.pid" "StrictModes no" "UsePAM no" \
            "PasswordAuthentication no" "KbdInteractiveAuthentication no" "PermitUserRC no" \
            "SetEnv HOME=$base/remoto" > "$base/$1.conf"
        /usr/sbin/sshd -D -f "$base/$1.conf" -E "$base/$1.log" < /dev/null > /dev/null 2>&1 &
        p=$!
        pids="$pids $p"
        espera=0
        while [ $espera -lt 50 ] && kill -0 $p 2>/dev/null; do
            grep -q "Server listening" "$base/$1.log" 2>/dev/null && return 0
            espera=$((espera + 1))
            sleep 0.1
        done
        kill $p 2>/dev/null
        rm -f "$base/$1.log"
    done
    fallo "sshd no arranca: $(cat "$base/$1.log" 2>/dev/null)"
}

mkdir "$base/remoto"
cat "$HOME"/.ssh/*.pub > "$base/autorizadas"
servidor uno
p1=$puerto_servidor
servidor dos
p2=$puerto_servidor
usuario=$(id -un)
printf '%s\n' "Host prueba" "  HostName 127.0.0.1" "  Port $p1" "Host *" "  User $usuario" \
    "  StrictHostKeyChecking accept-new" "  BatchMode yes" "  ConnectTimeout 5" > "$HOME/.ssh/config"

salida=$(ssh prueba 'echo hola' 2>&1) || fallo "conexión: $salida"
tiene "$salida" hola conexión
grep -q -F "[127.0.0.1]:$p1 ssh-ed25519" "$HOME/.ssh/known_hosts" || fallo "accept-new no escribió known_hosts"
for tipo in ed25519 rsa ecdsa; do
    salida=$(ssh -o IdentitiesOnly=yes -i "~/.ssh/id_$tipo" prueba "echo con $tipo" 2>&1) || fallo "$tipo: $salida"
    tiene "$salida" "con $tipo" "conexión con $tipo"
done

printf '#!/bin/sh\necho "frase de paso"\n' > "$base/pregunta"
chmod 700 "$base/pregunta"
salida=$(SSH_ASKPASS="$base/pregunta" SSH_ASKPASS_REQUIRE=force ssh -o BatchMode=no -o IdentitiesOnly=yes \
    -i "~/.ssh/con_frase" prueba 'echo abierta' 2>&1) || fallo "SSH_ASKPASS: $salida"
tiene "$salida" abierta SSH_ASKPASS
salida=$(ssh -o IdentitiesOnly=yes -i "~/.ssh/con_frase" prueba true 2>&1) && fallo "entró sin la contraseña"

ssh prueba 'exit 7' 2>/dev/null
codigo=$?
[ $codigo -eq 7 ] || fallo "código de salida: $codigo en vez de 7"

# -J: el primer ssh lanza otro. Su ruta no es ejecutable, así que debe usar «ssh» del PATH.
salida=$(ssh -J prueba -p "$p2" 127.0.0.1 'echo saltado' 2>&1) || fallo "-J: $salida"
tiene "$salida" saltado -J

# Otra llave de host bajo el mismo nombre: se rechaza, aun con accept-new.
salida=$(ssh -p "$p2" -o "HostKeyAlias=[127.0.0.1]:$p1" 127.0.0.1 true 2>&1) && fallo "aceptó una llave de host cambiada"
tiene "$salida" "REMOTE HOST IDENTIFICATION HAS CHANGED" "llave cambiada"
salida=$(ssh-keygen -R "[127.0.0.1]:$p1" 2>&1) || fallo "ssh-keygen -R: $salida"
grep -q -F "[127.0.0.1]:$p1 " "$HOME/.ssh/known_hosts" && fallo "-R no quitó la entrada"
grep -q -F "[127.0.0.1]:$p1 " "$HOME/.ssh/known_hosts.old" || fallo "-R no guardó known_hosts.old"

# Los extremos de los túneles. «pedir» recibe el puerto y, si es SOCKS, el del destino.
cat > "$base/tunel.py" <<'PY'
import socket, struct, sys

def servir(marca, archivo):
    s = socket.create_server(("127.0.0.1", 0))
    with open(archivo, "w") as f:
        f.write(f"{s.getsockname()[1]}\n")
    s.settimeout(30)
    while True:
        c, _ = s.accept()
        with c:
            c.settimeout(5)
            try:
                c.sendall(f"{marca}:".encode() + c.recv(100))
            except OSError:
                pass

def leer(c, n):
    datos = b""
    while len(datos) < n:
        trozo = c.recv(n - len(datos))
        if not trozo:
            raise OSError("conexión cerrada")
        datos += trozo
    return datos

def pedir(marca, puerto, destino=None):
    with socket.create_connection(("127.0.0.1", int(puerto)), timeout=3) as c:
        if destino:
            c.sendall(b"\5\1\0")
            assert leer(c, 2) == b"\5\0"
            c.sendall(b"\5\1\0\1\x7f\0\0\1" + struct.pack(">H", int(destino)))
            assert leer(c, 10)[1] == 0
        c.sendall(b"hola")
        esperado = f"{marca}:hola".encode()
        assert leer(c, len(esperado)) == esperado

try:
    {"servir": servir, "pedir": pedir}[sys.argv[1]](*sys.argv[2:])
except (OSError, AssertionError):
    sys.exit(1)
PY
marca=m$$-$(puerto)
python3 -I "$base/tunel.py" servir "$marca" "$base/eco" < /dev/null &
pids="$pids $!"
espera=0
while [ ! -s "$base/eco" ]; do
    espera=$((espera + 1))
    [ $espera -lt 50 ] || fallo "no arranca el servidor de eco"
    sleep 0.1
done
eco=$(cat "$base/eco")

tunel() { # -L, -R o -D
    for intento in 1 2 3 4 5; do
        local_=$(puerto)
        destino=
        case $1 in
        -D) reenvio=127.0.0.1:$local_ destino=$eco ;;
        *) reenvio=127.0.0.1:$local_:127.0.0.1:$eco ;;
        esac
        ssh -N -o ExitOnForwardFailure=yes "$1" "$reenvio" prueba < /dev/null > "$base/tunel.log" 2>&1 &
        p=$!
        pids="$pids $p"
        espera=0
        while [ $espera -lt 30 ] && kill -0 $p 2>/dev/null; do
            if python3 -I "$base/tunel.py" pedir "$marca" "$local_" $destino && kill -0 $p 2>/dev/null; then
                kill $p
                return 0
            fi
            espera=$((espera + 1))
            sleep 0.1
        done
        kill $p 2>/dev/null
    done
    fallo "túnel $1: $(cat "$base/tunel.log")"
}
tunel -L
tunel -R
tunel -D
exit 0
