# Con el bash para este equipo de «construir.sh --pc», que abre los programas sin permiso con el cargador de Linux.
fallo() { echo "$*" >&2; exit 1; }
es() { # descripción esperado obtenido
    [ "$2" = "$3" ] || fallo "$1: esperaba «$2» y dio «$3»"
}

es versión 5.3 "$(bash -c 'echo ${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}')"
es "sintaxis de bash" "3 c b=2 HOLA" "$(bash -c 'a=(a b c); declare -A m=([b]=2); for k in "${!m[@]}"; do x="$k=${m[$k]}"; done; h=hola; echo "${#a[@]} ${a[-1]} $x ${h^^}"')"
es "sustitución de procesos" "a b" "$(bash -c 'paste -d " " <(echo a) <(echo b)')"
es tubería "3 1" "$(bash -c 'exit 3 | false; echo "${PIPESTATUS[*]}"')"
es "argumento" "a b" "$(bash -c 'echo "$1"' x 'a b')"

# Lo propio del port: scripts con intérpretes que en Android están en otra carpeta.
printf '#!/no/existe/env bash\necho "env $1 ${BASH_VERSION:0:3}"\n' > uno
printf '#!/no/existe/bash -e\necho "$-"; false; echo sigue\n' > dos
printf '#!/no/existe/env -S bash -c\n' > tres
printf '#!/no/existe/nada\n' > cuatro
printf 'echo "sin cabecera $1"\n' > cinco
chmod 755 uno dos tres cuatro cinco
es "#! con env" "env a b 5.3" "$(bash -c './uno "a b"')"
case $(bash -c ./dos) in *e*sigue*) fallo "#! con argumento: no se detuvo" ;; *e*) ;; *) fallo "#! con argumento" ;; esac
bash -c ./cuatro 2> error && fallo "abrió un intérprete que no existe"
es "código sin intérprete" 126 "$(bash -c './cuatro 2> /dev/null; echo $?')"
es "script sin #!" "sin cabecera x" "$(bash -c './cinco x')"
es "orden que no existe" 127 "$(bash -c 'noexiste 2> /dev/null; echo $?')"
echo 'echo no' > seis
es "sin permiso" 126 "$(bash -c './seis 2> /dev/null; echo $?')"
