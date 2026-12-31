// El programa `python3`: el Python para Android de python.org solo trae la biblioteca, para usarla dentro de una app.
//
// Se abre con linker64 (ver aurx.c en Terxminator), así que Python no puede saber quién es: le diría al programa
// que sys.executable es el cargador. Aquí se le dice que es ~/.local/bin/python3, que sí se puede ejecutar, o el
// python del entorno virtual desde el que se le llama.
#include <Python.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// [path] sin su última parte. Falso si no le queda nada.
static int parent(char *path) {
    char *slash = strrchr(path, '/');
    if (slash == NULL || slash == path) return 0;
    *slash = '\0';
    return 1;
}

static int join(char *out, const char *folder, const char *rest) {
    int length = snprintf(out, PATH_MAX, "%s/%s", folder, rest);
    return length > 0 && length < PATH_MAX;
}

// Si [candidate] es el python de un entorno virtual: <entorno>/bin/python…, con <entorno>/pyvenv.cfg.
static int in_venv(const char *candidate) {
    char folder[PATH_MAX], file[PATH_MAX];
    if (strlen(candidate) >= sizeof folder || access(candidate, F_OK) != 0) return 0;
    strcpy(folder, candidate);
    return parent(folder) && parent(folder) && join(file, folder, "pyvenv.cfg") && access(file, R_OK) == 0;
}

static int absolute(const char *path, char *out) {
    char cwd[PATH_MAX];
    if (path[0] == '/') return snprintf(out, PATH_MAX, "%s", path) < PATH_MAX;
    return getcwd(cwd, sizeof cwd) != NULL && join(out, cwd, path);
}

// La ruta con que se llamó a python se pierde en el lanzador, pero la shell la deja en `_`, y _terxminator.py
// hace lo mismo. Si no dice nada de python (lo llamó otro programa), decide el entorno activado.
static void find_executable(const char *base, char *executable) {
    const char *called = getenv("_"), *venv = getenv("VIRTUAL_ENV");
    const char *name = called == NULL ? NULL : strrchr(called, '/');
    if (name != NULL && strncmp(name + 1, "python", 6) == 0) {
        if (absolute(called, executable) && in_venv(executable)) return;
    } else if (venv != NULL && venv[0] == '/' && join(executable, venv, "bin/python3") && in_venv(executable)) {
        return;
    }
    strcpy(executable, base);
}

int main(int argc, char **argv) {
    char program[PATH_MAX], prefix[PATH_MAX], local[PATH_MAX], base[PATH_MAX], executable[PATH_MAX];
    // ~/.local/share/python/bin/python3
    if (realpath(argv[0], program) == NULL) {
        perror("python3");
        return 1;
    }
    strcpy(prefix, program);
    if (!parent(prefix) || !parent(prefix)) return 1;
    strcpy(local, prefix);
    if (!parent(local) || !parent(local) || !join(base, local, "bin/python3")) return 1;
    find_executable(base, executable);
    unsetenv("_"); // que no lo hereden los python que lance este

    PyConfig config;
    PyConfig_InitPythonConfig(&config);
    PyStatus status = PyConfig_SetBytesArgv(&config, argc, argv);
    if (!PyStatus_Exception(status)) status = PyConfig_SetBytesString(&config, &config.home, prefix);
    if (!PyStatus_Exception(status)) status = PyConfig_SetBytesString(&config, &config.executable, executable);
    if (!PyStatus_Exception(status)) status = PyConfig_SetBytesString(&config, &config.base_executable, base);
    if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) Py_ExitStatusException(status);
    return Py_RunMain();
}
