"""Ejecuta las pruebas de cada port: ports/<nombre>/pruebas/*.sh con varias shells y *.lua dentro de Neovim.

    python3 tools/probar.py [port...]

Cada prueba corre en un HOME temporal con el port instalado y sus comandos en el PATH. EJECUTA CÓDIGO DE LOS
PORTS: no lanzarlo con uno ajeno sin leerlo.

Los programas de un port nativo son para arm64. Se prueban los mismos compilados para este equipo, si están en
salida/<port>-pc/src (ports/<port>/construir.sh --pc); si no, se saltan. Los abre el cargador del sistema, porque
se instalan sin permiso de ejecución, que es lo que pasa en Android.

Lo más parecido a la tablet es mksh, y «android» lo combina con toybox. Son opcionales en el PC y obligatorios
en la CI (--todo), que también exige nvim. La prueba definitiva es en la tablet.
"""
import argparse
import concurrent.futures
import glob
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile

import reglas

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHELLS = {"dash": ["dash"], "bash": ["bash", "--posix"], "busybox": ["busybox", "sh"], "mksh": ["mksh"]}
NECESARIAS = {"dash", "bash", "busybox"}
CARGADOR = "/lib64/ld-linux-x86-64.so.2"


def disponibles():
    """Nombre → (orden de la shell, ruta de toybox o None), con las que haya en este equipo."""
    encontradas = {}
    for nombre, (programa, *opciones) in SHELLS.items():
        ruta = shutil.which(programa)
        if ruta:
            encontradas[nombre] = ([ruta, *opciones], None)
    toybox = shutil.which("toybox")
    if toybox and "mksh" in encontradas:
        encontradas["android"] = (encontradas["mksh"][0], toybox)
    return encontradas


def enlazar_toybox(toybox, carpeta):
    for nombre in subprocess.run([toybox], capture_output=True, text=True, check=True).stdout.split():
        if "/" not in nombre:
            os.symlink(toybox, os.path.join(carpeta, nombre))


def para_este_equipo(port, compilado):
    """Los archivos del port, con los de src/ sacados de [compilado]."""
    archivos = {}
    for origen, destino in ((f["from"], f["to"]) for f in port.datos["files"]):
        if not origen.startswith("src/"):
            archivos[destino] = reglas.leer_bytes(os.path.join(port.carpeta, origen))
        elif not origen.endswith("/"):
            archivos[destino] = reglas.leer_bytes(os.path.join(compilado, origen.removeprefix("src/")))
        else:
            base = os.path.join(compilado, origen.removeprefix("src/"))
            for ruta in glob.glob(os.path.join(glob.escape(base), "**"), recursive=True, include_hidden=True):
                if os.path.isfile(ruta):
                    archivos[destino + os.path.relpath(ruta, base)] = reglas.leer_bytes(ruta)
    return archivos


def ejecutar(port, archivos, prueba, shell, toybox):
    """El texto del fallo, o None. [shell] es la orden que ejecuta los scripts, o la de nvim."""
    with tempfile.TemporaryDirectory() as raiz:
        home, bin_, tmp = (os.path.join(raiz, n) for n in ("home", "home/.local/bin", "tmp"))
        applets = os.path.join(raiz, "toybox")
        for carpeta in (home, bin_, tmp, applets):
            os.makedirs(carpeta)
        if toybox:
            enlazar_toybox(toybox, applets)
        for destino, datos in archivos.items():
            ruta = os.path.join(home, destino)
            os.makedirs(os.path.dirname(ruta), exist_ok=True)
            with open(ruta, "wb") as archivo:
                archivo.write(datos)
        for nombre, destino in port.comandos.items():
            script = os.path.join(home, destino)
            if archivos[destino].startswith(reglas.ELF):
                abre = [CARGADOR]
            else:
                abre = shell
                sintaxis = subprocess.run([*shell, "-n", script], capture_output=True, text=True)
                if sintaxis.returncode != 0:
                    return sintaxis.stderr
            lanzador = os.path.join(bin_, nombre)
            with open(lanzador, "w") as archivo:
                archivo.write(f'#!/bin/sh\nexec {shlex.join([*abre, script])} "$@"\n')
            os.chmod(lanzador, 0o755)
        entorno = {
            "HOME": home, "TMPDIR": tmp, "PATH": f"{bin_}:{applets}:/usr/bin:/bin", "LANG": "C.UTF-8", "TERM": "xterm-256color",
            "EDITOR": "nvim", "XDG_CONFIG_HOME": f"{home}/.config", "XDG_DATA_HOME": f"{home}/.local/share",
            "XDG_STATE_HOME": f"{home}/.local/state",
        }
        try:
            lua = f"lua local bien, error = pcall(dofile, {json.dumps(os.path.abspath(prueba))}) " \
                  "if not bien then io.stderr:write(tostring(error), '\\n') vim.cmd('cquit') end vim.cmd('qall!')"
            orden = [*shell, "-c", lua] if prueba.endswith(".lua") else [*shell, os.path.abspath(prueba)]
            resultado = subprocess.run(orden, cwd=home, env=entorno, timeout=180,
                                       stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace")
        except subprocess.TimeoutExpired:
            return "tardó más de 180 segundos"
        return None if resultado.returncode == 0 else resultado.stdout + resultado.stderr or "falló sin decir por qué"


def main():
    parser = argparse.ArgumentParser(description="Prueba los scripts de los ports.")
    parser.add_argument("nombres", nargs="*", metavar="port")
    parser.add_argument("--ports", default=os.path.join(RAIZ, "ports"))
    parser.add_argument("--todo", action="store_true", help="exige todas las shells, toybox y nvim")
    args = parser.parse_args()
    ports = reglas.leer_ports(args.ports)
    desconocidos = set(args.nombres) - {p.nombre for p in ports}
    reglas.exigir(not desconocidos, f"no existe: {', '.join(sorted(desconocidos))}")
    shells, nvim = disponibles(), shutil.which("nvim")
    necesarias = {*SHELLS, "android"} if args.todo else NECESARIAS
    reglas.exigir(necesarias <= shells.keys(), f"faltan shells: {', '.join(sorted(necesarias - shells.keys()))}")
    reglas.exigir(nvim or not args.todo, "falta nvim")

    trabajos = []
    for port in ports:
        if args.nombres and port.nombre not in args.nombres:
            continue
        pruebas = sorted(glob.glob(os.path.join(glob.escape(port.carpeta), "pruebas", "*")))
        reglas.exigir(any(p.endswith(".sh") for p in pruebas) or not port.comandos,
                      f"{port.nombre} tiene comandos, pero no pruebas")
        archivos = port.archivos
        # Si los comandos son scripts, la prueba pone algo en lugar de los programas que abren.
        if any(archivos[destino].startswith(b"\x7fELF") for destino in port.comandos.values()):
            compilado = os.path.join(RAIZ, "salida", f"{port.nombre}-pc", "src")
            if not os.path.isdir(compilado):
                print(f"SALTA {port.nombre}: falta compilarlo para este equipo (construir.sh --pc)")
                continue
            archivos = para_este_equipo(port, compilado)
        for prueba in pruebas:
            reglas.exigir(prueba.endswith((".sh", ".lua")), f"{prueba} no es .sh ni .lua")
            if prueba.endswith(".sh"):
                trabajos += [(port, archivos, prueba, nombre, *shell) for nombre, shell in shells.items()]
            elif nvim:
                trabajos.append((port, archivos, prueba, "nvim", [nvim, "--headless", "-i", "NONE"], None))
            else:
                print(f"SALTA {port.nombre}/{os.path.basename(prueba)}: no hay nvim")
    fallos = 0
    with concurrent.futures.ThreadPoolExecutor(4) as grupo:
        errores = grupo.map(lambda t: ejecutar(t[0], t[1], t[2], t[4], t[5]), trabajos)
        for (port, _, prueba, shell, *_), error in zip(trabajos, errores):
            print(f"{'bien ' if error is None else 'FALLA'} {port.nombre}/{os.path.basename(prueba)} con {shell}")
            if error is not None:
                fallos += 1
                print(error.rstrip())
    reglas.exigir(fallos == 0, f"{fallos} prueba(s) con fallos")


if __name__ == "__main__":
    try:
        main()
    except reglas.Fallo as fallo:
        sys.exit(f"probar: {fallo}")
