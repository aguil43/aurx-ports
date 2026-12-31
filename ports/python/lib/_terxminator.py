"""Lo que Python necesita para lanzar programas y comprobar certificados dentro de Terxminator."""
import os

LINKER = "/system/bin/linker64"
CERTIFICATES = ("/apex/com.android.conscrypt/cacerts", "/system/etc/security/cacerts")


def _find(program, cwd, env):
    """El archivo que abriría execvpe, o None."""
    if os.path.dirname(program):
        found = os.path.join(os.fsdecode(cwd), program) if cwd is not None else program
        return found if os.path.isfile(found) else None
    for folder in os.get_exec_path(env):
        found = os.path.join(os.fsdecode(folder), program)
        if os.path.isfile(found) and os.access(found, os.X_OK):
            return found
    return None


def _interpreter(line):
    """El programa y el argumento de una línea «#!», sin `env`, que en Android no está en /usr/bin."""
    program, _, argument = line[2:].decode(errors="surrogateescape").strip().partition(" ")
    argument = argument.strip()
    if os.path.basename(program) == "env":
        program, _, argument = argument.removeprefix("-S").strip().partition(" ")
        argument = argument.strip()
    if program in ("/bin/sh", "/usr/bin/sh"):
        program = "/system/bin/sh"
    return program, [argument] if argument else []


def prepare(args, executable, cwd, env):
    """
    (args, executable, env) para subprocess. Android no deja ejecutar los archivos de la carpeta personal, pero sí
    abrirlos con su intérprete o, si son programas, con linker64.
    """
    try:
        return _prepare(list(args), os.fsdecode(executable), cwd, env, 0)
    except (OSError, TypeError, ValueError):
        return args, executable, env  # que falle donde siempre


def _prepare(args, executable, cwd, env, depth):
    found = _find(executable, cwd, env)
    if found is None or depth > 3:
        return args, executable, env
    if os.path.basename(found).startswith("python"):
        env = {k: v for k, v in (os.environ if env is None else env).items() if os.fsdecode(k) != "_"}
        env["_"] = os.path.abspath(found)  # lo lee python3.c
    real = os.path.realpath(found)
    home = os.path.realpath(os.path.expanduser("~"))
    if not real.startswith(home + "/"):
        if os.path.basename(real) == "libaurx.so":
            # Sin esa variable no arranca el lanzador de aurx.
            if env is not None and "AURX_DIR" in os.environ and "AURX_DIR" not in map(os.fsdecode, env):
                env = {**env, "AURX_DIR": os.environ["AURX_DIR"]}
        return args, executable, env
    if not os.access(real, os.X_OK):
        return args, executable, env
    with open(real, "rb") as file:
        line = file.readline(256)
    if line.startswith(b"\x7fELF"):
        return [LINKER, real, *args[1:]], LINKER, env
    if line.startswith(b"#!"):
        program, extra = _interpreter(line)
        if program:
            return _prepare([program, *extra, found, *args[1:]], program, None, env, depth + 1)
    return args, executable, env


def certificates():
    """Los certificados del sistema, en PEM. OpenSSL no sabe leer esas carpetas: cambió cómo se llaman los archivos."""
    for folder in CERTIFICATES:
        found = []
        try:
            for entry in os.scandir(folder):
                with open(entry.path, encoding="ascii", errors="ignore") as file:
                    text = file.read()
                start, end = text.find("-----BEGIN CERTIFICATE-----"), text.find("-----END CERTIFICATE-----")
                if 0 <= start < end:
                    found.append(text[start:end] + "-----END CERTIFICATE-----\n")
        except OSError:
            continue
        if found:
            return "".join(found)
    return ""
