# Con el Python para este equipo de «construir.sh --pc». No prueba lo propio de Android: linker64 y sus certificados.
fallo() { echo "$*" >&2; exit 1; }
es() { # descripción esperado obtenido
    [ "$2" = "$3" ] || fallo "$1: esperaba «$2» y dio «$3»"
}
prueba() { # descripción orden...
    que=$1
    shift
    salida=$("$@" 2>&1) || fallo "$que: $salida"
}
BASE=$HOME/.local/share/python

es versión "Python 3.14.11" "$(python --version)"
es rutas "$HOME/.local/bin/python3 $BASE $BASE" "$(python3 -c 'import sys; print(sys.executable, sys.prefix, sys.base_prefix)')"
es argumentos "['-c', 'a b', '']" "$(python3 -c 'import sys; print(sys.argv)' 'a b' '')"
python3 -c 'raise SystemExit(7)'
es "código de salida" 7 $?
prueba módulos python3 -c 'import ssl, sqlite3, ctypes, lzma, bz2, zlib, hashlib, zoneinfo, asyncio, decimal, _terxminator'

cat > sub.py <<'FIN'
import os, subprocess, sys
def sale(orden, **mas):
    return subprocess.run(orden, capture_output=True, text=True, check=True, **mas).stdout.strip()
quien = "import sys; print(sys.executable)"
assert sale([sys.executable, "-c", quien]) == sys.executable
assert os.path.dirname(sale(["python3", "-c", quien])) == os.path.dirname(sys.executable)
assert sale([sys.executable, "-c", "import os; print('_' in os.environ)"]) == "False"
assert sale("echo $((1+1))", shell=True) == "2"
def script(nombre, texto):
    with open(nombre, "w") as archivo:
        archivo.write(texto)
    os.chmod(nombre, 0o755)
script("a.sh", '#!/bin/sh\necho "a:$1"\n')
script("b.py", "#!/usr/bin/env python3\nimport sys; print(sys.argv)\n")
script("no", "#!/bin/sh\n")
os.chmod("no", 0o644)
assert sale(["./a.sh", "x y"]) == "a:x y"
assert sale(["./a.sh", "z"], env={"PATH": "/bin"}, cwd=".") == "a:z"
assert sale(["b.py", "x"], env={"PATH": os.getcwd() + ":" + os.environ["PATH"]}) == repr([os.path.abspath("b.py"), "x"])
for orden, error in ((["./no"], PermissionError), (["./nada"], FileNotFoundError)):
    try:
        subprocess.run(orden)
    except error:
        pass
    else:
        raise AssertionError(orden)
FIN
prueba subprocesos python3 sub.py

# Un entorno: activado, y por la ruta de su python desde otro programa.
prueba venv python3 -m venv entorno
es "venv por su ruta desde Python" "$HOME/entorno" "$(python3 -c 'import subprocess; subprocess.run(["entorno/bin/python", "-c", "import sys; print(sys.prefix)"])')"
. entorno/bin/activate
es "venv activado" "$HOME/entorno $BASE" "$(python -c 'import sys; print(sys.prefix, sys.base_prefix)')"
prueba "subprocesos en el entorno" python "$HOME/sub.py"
prueba "venv dentro de otro" python -m venv otro
es "enlace del segundo entorno" "$HOME/.local/bin/python3" "$(readlink otro/bin/python3)"
case $(pip --version) in *"$HOME/entorno/"*) ;; *) fallo "pip no es el del entorno: $(pip --version)" ;; esac
deactivate
es "venv desactivado" "$BASE" "$(python -c 'import sys; print(sys.prefix)')"

# pip instala fuera del port. Un paquete hecho aquí, para no depender de la red.
python3 - <<'FIN'
import zipfile
with zipfile.ZipFile("hola-1.0-py3-none-any.whl", "w") as z:
    z.writestr("hola.py", "def main(): print('hola')\n")
    z.writestr("hola-1.0.dist-info/METADATA", "Metadata-Version: 2.1\nName: hola\nVersion: 1.0\n")
    z.writestr("hola-1.0.dist-info/WHEEL", "Wheel-Version: 1.0\nGenerator: x\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
    z.writestr("hola-1.0.dist-info/entry_points.txt", "[console_scripts]\nhola = hola:main\n")
    z.writestr("hola-1.0.dist-info/RECORD", "")
FIN
prueba pip pip install --no-index ./hola-1.0-py3-none-any.whl
[ -f "$HOME/.local/lib/python3.14/site-packages/hola.py" ] || fallo "pip no instaló en ~/.local: $salida"
es "programa instalado con pip" hola "$(python3 -c 'import subprocess; subprocess.run(["hola"])')"

# El depurador, sin terminal y en uno.
printf 'x = 1\nx = x + 41\nprint(x)\n' > programa.py
printf 'n\nn\np x\nq\n' | python3 -m pdb programa.py > pdb.txt 2>&1
grep -q '^(Pdb) 42$' pdb.txt || fallo "pdb: $(cat pdb.txt)"
cat > terminal.py <<'FIN'
import os, pty, select, sys, time
def habla(orden, teclas):
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(orden[0], orden)
    todo = b""
    def lee(hasta):
        nonlocal todo
        fin = time.time() + 10
        while hasta not in todo and time.time() < fin:
            if select.select([fd], [], [], 0.2)[0]:
                try:
                    todo += os.read(fd, 65536)
                except OSError:
                    break
        assert hasta in todo, (hasta, todo)
    for espera, tecla in teclas:
        lee(espera)
        todo = b""
        os.write(fd, tecla)
    os.close(fd)
    os.waitpid(pid, 0)
# Flecha arriba repite la orden anterior; flecha izquierda edita.
habla([sys.executable, "-m", "pdb", "programa.py"],
      [(b"(Pdb)", b"p 40+\x1bOD\x1bOC2\r"), (b"42", b"\x1bOA\r"), (b"42", b"q\r")])
habla([sys.executable, "-q"], [(b">>>", b"6*7\r"), (b"42", b"exit()\r")])
habla([sys.executable, "-c", "import readline; print('<' + input('nombre: ') + '>')"], [(b"nombre: ", b"bc\x1bOD\x1bODa\r"), (b"<abc>", b"")])
FIN
prueba terminal python3 terminal.py
