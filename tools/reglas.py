"""Las reglas de la app para índices, paquetes y Portfile (core/aurx de Terxminator: Index.kt, Rules.kt,
Spdx.kt, PackageExtractor.kt y ConflictPlanner.kt). Un paquete mal formado deja sin servicio el índice
entero, así que aquí se rechaza todo lo que la app rechazaría.
"""
import datetime
import json
import os
import re
import unicodedata

NOMBRE = re.compile(r"[a-z0-9][a-z0-9._+-]{0,63}")
VERSION = re.compile(r"[0-9A-Za-z][0-9A-Za-z._+~-]{0,63}")
SHA256 = re.compile(r"[0-9a-f]{64}")
LICENCIA = re.compile(r"[A-Za-z0-9.-]+\+?|(DocumentRef-[A-Za-z0-9.-]+:)?LicenseRef-[A-Za-z0-9.-]+")
EXCEPCION = re.compile(r"[A-Za-z0-9.-]+")
OPERADORES = {"AND", "OR", "WITH"}
NATIVO = "native_overlay"  # además de scripts, programas para arm64
TIPOS = ("home_overlay", NATIVO)
MIN_APP_NATIVO = 8  # Terxminator 1.6.0
RESERVADOS = (".ssh", ".local/bin", ".local/state/aurx")
DE_LA_APP = {"aurx", "nvim", "vi", "vim"}
MAX_ENTERO = 2**31 - 1
MAX_SERIAL = 2**63 - 1
MAX_INDICE = 5 * 1024 * 1024
MAX_PAQUETE = 50 * 1024 * 1024
MAX_INSTALADO = 200 * 1024 * 1024
MAX_ARCHIVOS = 10_000
ELF = b"\x7fELF"

CAMPOS = {"schema", "name", "version", "revision", "type", "summary", "license", "homepage", "min_app", "files",
          "commands"}
EN_INDICE = ("name", "version", "revision", "type", "summary", "license", "homepage", "min_app")


class Fallo(Exception):
    """Algo no cumple las reglas; el mensaje es para quien lo publica."""


def exigir(condicion, mensaje):
    if not condicion:
        raise Fallo(mensaje)


def largo(texto):
    """Como lo cuenta la app: en unidades UTF-16, donde un emoji ocupa dos."""
    return len(texto.encode("utf-16-le", "surrogatepass")) // 2


def es_texto(valor, maximo):
    return (isinstance(valor, str) and valor.strip() != "" and largo(valor) <= maximo
            and not any(unicodedata.category(c) in ("Cc", "Cf", "Cs", "Zl", "Zp") for c in valor))


def es_nombre(valor):
    return isinstance(valor, str) and NOMBRE.fullmatch(valor) is not None


def es_version(valor):
    return isinstance(valor, str) and VERSION.fullmatch(valor) is not None


def es_entero(valor, maximo=MAX_ENTERO):
    return type(valor) is int and 1 <= valor <= maximo


def es_web(valor):
    return es_texto(valor, 512) and valor.startswith(("https://", "http://"))


def es_ruta(valor, maximo=255):
    """Relativa, sin segmentos vacíos, «.» ni «..». Cada nombre debe caber también en el disco (255 bytes)."""
    return (es_texto(valor, maximo) and "\\" not in valor
            and all(p not in ("", ".", "..") and len(p.encode()) <= 255 for p in valor.split("/")))


def es_reservada(ruta):
    return any(ruta == r or ruta.startswith(r + "/") or r.startswith(ruta + "/") for r in RESERVADOS)


def es_licencia(valor):
    """Solo la forma de la expresión SPDX, no que el identificador exista."""
    if not es_texto(valor, 256) or any(c.isspace() and c != " " for c in valor):
        return False
    partes = re.findall(r"\(|\)|[^\s()]+", valor)
    en = 0

    def tomar():
        nonlocal en
        en += 1
        return partes[en - 1] if en <= len(partes) else None

    def sigue(esperado):
        nonlocal en
        if en < len(partes) and partes[en] == esperado:
            en += 1
            return True
        return False

    def factor():
        if sigue("("):
            return expresion() and sigue(")")
        licencia = tomar()
        if licencia is None or licencia in OPERADORES or not LICENCIA.fullmatch(licencia):
            return False
        if not sigue("WITH"):
            return True
        excepcion = tomar()
        return excepcion is not None and excepcion not in OPERADORES and EXCEPCION.fullmatch(excepcion) is not None

    def expresion():
        while True:
            if not factor():
                return False
            if not sigue("AND") and not sigue("OR"):
                return True

    return expresion() and en == len(partes)


def leer_json(datos, donde):
    def sin_repetir(pares):
        exigir(len({clave for clave, _ in pares}) == len(pares), f"{donde}: hay claves repetidas")
        return dict(pares)

    try:
        return json.loads(datos.decode("utf-8"), object_pairs_hook=sin_repetir)
    except (ValueError, RecursionError) as error:
        raise Fallo(f"{donde}: no es JSON válido en UTF-8: {error}") from None


def leer_bytes(ruta):
    try:
        with open(ruta, "rb") as archivo:
            return archivo.read()
    except OSError as error:
        raise Fallo(f"no se puede leer {ruta}: {error.strerror}") from None


def comandos_android():
    lista = os.path.join(os.path.dirname(os.path.abspath(__file__)), "comandos-android.txt")
    lineas = leer_bytes(lista).decode().splitlines()
    return {nombre for linea in lineas if not linea.startswith("#") for nombre in linea.split()}


def revisar_datos(paquete, donde):
    """Los campos que comparten el Portfile y el índice."""
    def campo(clave, valido):
        exigir(clave in paquete and valido(paquete[clave]), f"{donde}: «{clave}» falta o no es válido")

    campo("name", es_nombre)
    campo("version", es_version)
    campo("revision", es_entero)
    campo("type", lambda v: v in TIPOS)
    campo("summary", lambda v: es_texto(v, 200))
    campo("license", es_licencia)
    campo("min_app", es_entero)
    if "homepage" in paquete:
        campo("homepage", es_web)
    exigir(paquete["type"] != NATIVO or paquete["min_app"] >= MIN_APP_NATIVO,
           f"{donde}: un {NATIVO} necesita «min_app» {MIN_APP_NATIVO} o más")


def revisar_rutas(rutas, donde):
    """Los destinos en ~ de un paquete."""
    exigir(0 < len(rutas) <= MAX_ARCHIVOS, f"{donde}: debe tener entre 1 y {MAX_ARCHIVOS} archivos")
    todas = set()
    for ruta in rutas:
        # Dentro del ZIP cuenta también «home/».
        exigir(isinstance(ruta, str) and es_ruta("home/" + ruta), f"{donde}: ruta no válida: {ruta!r}")
        exigir(not es_reservada(ruta), f"{donde}: ~/{ruta} es un sitio reservado")
        exigir(ruta not in todas, f"{donde}: dos archivos van a ~/{ruta}")
        todas.add(ruta)
    for ruta in todas:
        for carpeta in carpetas(ruta):
            exigir(carpeta not in todas, f"{donde}: ~/{carpeta} es a la vez archivo y carpeta")


def carpetas(ruta):
    partes = ruta.split("/")
    return ["/".join(partes[:n]) for n in range(1, len(partes))]


def revisar_comandos(comandos, rutas, donde):
    exigir(isinstance(comandos, dict), f"{donde}: «commands» no es un objeto")
    android = comandos_android()
    for nombre, destino in comandos.items():
        exigir(es_nombre(nombre), f"{donde}: nombre de comando no válido: {nombre!r}")
        exigir(nombre not in DE_LA_APP, f"{donde}: el comando {nombre} es de la app")
        exigir(nombre not in android, f"{donde}: Android ya tiene un programa llamado {nombre}")
        exigir(isinstance(destino, str) and destino in rutas,
               f"{donde}: el comando {nombre} no apunta a un archivo del paquete")


def es_programa_arm64(datos):
    """ELF de 64 bits, little endian, ET_DYN (lo único que abre linker64) y EM_AARCH64."""
    return len(datos) >= 20 and datos[4:6] == b"\2\1" and datos[16:20] == b"\3\0\xb7\0"


def revisar_contenido(archivos, comandos, donde, tipo):
    """[archivos]: destino en ~ → bytes."""
    total = sum(map(len, archivos.values()))
    exigir(0 < total <= MAX_INSTALADO, f"{donde}: instalado debe ocupar entre 1 byte y 200 MB")
    for ruta, datos in archivos.items():
        if datos.startswith(ELF):
            exigir(tipo == NATIVO, f"{donde}: ~/{ruta} es un programa y el tipo {tipo} no lo permite")
            exigir(es_programa_arm64(datos), f"{donde}: ~/{ruta} no es un programa para arm64")
    for nombre, destino in comandos.items():
        datos = archivos[destino]
        exigir(datos.startswith(ELF) or b"\0" not in datos and b"\r\n" not in datos,
               f"{donde}: el comando {nombre} no es un script con saltos de línea de Unix")


def revisar_conjunto(paquetes):
    """Que todos se puedan instalar a la vez. [paquetes]: lista de (nombre, rutas, comandos)."""
    nombres, duenos, comandos = set(), {}, {}
    for nombre, rutas, propios in paquetes:
        exigir(nombre not in nombres, f"hay dos paquetes llamados {nombre}")
        nombres.add(nombre)
        for ruta in rutas:
            exigir(ruta not in duenos, f"{nombre} y {duenos.get(ruta)} instalan ~/{ruta}")
            duenos[ruta] = nombre
        for comando in propios:
            exigir(comando not in comandos, f"{nombre} y {comandos.get(comando)} tienen el comando {comando}")
            comandos[comando] = nombre
    for ruta, nombre in duenos.items():
        for carpeta in carpetas(ruta):
            exigir(carpeta not in duenos, f"~/{carpeta} es un archivo de {duenos.get(carpeta)} y una carpeta de {nombre}")


def leer_indice(datos):
    """Un index.json tan estricto como el de la app, y además con las rutas que usa este repositorio."""
    exigir(len(datos) <= MAX_INDICE, "el índice pasa de 5 MB")
    indice = leer_json(datos, "index.json")
    exigir(isinstance(indice, dict) and type(indice.get("schema")) is int and indice["schema"] == 1,
           "index.json: «schema» debe ser 1")
    exigir(es_nombre(indice.get("repository")), "index.json: «repository» no es válido")
    exigir(es_entero(indice.get("serial"), MAX_SERIAL), "index.json: «serial» no es válido")
    try:
        datetime.datetime.strptime(indice.get("generated"), "%Y-%m-%dT%H:%M:%SZ")
    except (TypeError, ValueError):
        raise Fallo("index.json: «generated» no es válido") from None
    exigir(isinstance(indice.get("packages"), list), "index.json: «packages» no es una lista")
    for numero, paquete in enumerate(indice["packages"]):
        donde = f"index.json, paquete {numero + 1}"
        exigir(isinstance(paquete, dict), f"{donde}: no es un objeto")
        revisar_datos(paquete, donde)
        archivo = paquete.get("archive")
        exigir(isinstance(archivo, dict) and archivo.get("path") == ruta_zip(paquete)
               and isinstance(archivo.get("sha256"), str) and SHA256.fullmatch(archivo["sha256"])
               and es_entero(archivo.get("size"), MAX_PAQUETE)
               and es_entero(archivo.get("installed_size"), MAX_INSTALADO), f"{donde}: «archive» no es válido")
        comandos = paquete.get("commands", {})
        exigir(isinstance(comandos, dict) and all(es_nombre(n) and es_ruta(r) for n, r in comandos.items()),
               f"{donde}: «commands» no es válido")
    nombres = [p["name"] for p in indice["packages"]]
    exigir(len(set(nombres)) == len(nombres), "index.json: hay paquetes repetidos")
    return indice


def ruta_zip(paquete):
    return f"packages/{paquete['name']}-{paquete['version']}-{paquete['revision']}.zip"


class Port:
    """Un port ya leído y comprobado: [datos] es su Portfile; [archivos], destino en ~ → bytes."""

    def __init__(self, carpeta):
        self.carpeta = carpeta
        donde = os.path.join(carpeta, "Portfile")
        datos = leer_json(leer_bytes(donde), donde)
        exigir(isinstance(datos, dict) and type(datos.get("schema")) is int and datos["schema"] == 1,
               f"{donde}: «schema» debe ser 1")
        sobran = sorted(set(datos) - CAMPOS)
        exigir(not sobran, f"{donde}: campos desconocidos: {', '.join(map(repr, sobran))}")
        revisar_datos(datos, donde)
        self.nombre = datos["name"]
        exigir(os.path.basename(os.path.abspath(carpeta)) == self.nombre,
               f"{donde}: la carpeta debe llamarse {self.nombre}")

        lista = datos.get("files")
        exigir(isinstance(lista, list) and all(
            isinstance(f, dict) and set(f) == {"from", "to"} and es_texto(f["to"], 4096)
            and es_ruta(f["from"].removesuffix("/") if isinstance(f["from"], str) else None) for f in lista),
            f"{donde}: «files» no es una lista de «from» y «to» válidos")
        lista = [par for f in lista for par in self._expandir(f["from"], f["to"], donde)]
        destinos = [destino for _, destino in lista]
        revisar_rutas(destinos, donde)
        self.comandos = datos.get("commands", {})
        revisar_comandos(self.comandos, destinos, donde)
        exigir(any(origen == "LICENSE" for origen, _ in lista),
               f"{donde}: el paquete debe instalar el texto de su licencia (LICENSE)")
        self.archivos = {destino: self._leer(origen) for origen, destino in sorted(lista, key=lambda par: par[1])}
        revisar_contenido(self.archivos, self.comandos, donde, datos["type"])
        self.datos = datos

    def _expandir(self, origen, destino, donde):
        """Una carpeta («src/lua/» → «…/lua/») vale por todos sus archivos."""
        exigir(origen.endswith("/") == destino.endswith("/"), f"{donde}: {origen} y {destino}: las dos con / o ninguna")
        if not origen.endswith("/"):
            return [(origen, destino)]
        base, pares = os.path.join(self.carpeta, origen), []
        for carpeta, subcarpetas, archivos in os.walk(base):
            # _leer rechaza los enlaces a archivos; os.walk no entra en los que llevan a carpetas.
            for nombre in archivos + [c for c in subcarpetas if os.path.islink(os.path.join(carpeta, c))]:
                relativa = os.path.relpath(os.path.join(carpeta, nombre), base)
                pares.append((origen + relativa, destino + relativa))
        exigir(pares, f"{donde}: no hay archivos en {origen}")
        return pares

    def _leer(self, relativa):
        ruta = self.carpeta
        for parte in relativa.split("/"):
            ruta = os.path.join(ruta, parte)
            exigir(not os.path.islink(ruta), f"no se admiten enlaces: {ruta}")
        exigir(os.path.isfile(ruta), f"no existe el archivo {ruta}")
        exigir(os.path.getsize(ruta) <= MAX_INSTALADO, f"{ruta} pasa de 200 MB")
        return leer_bytes(ruta)


def leer_ports(raiz):
    """Todos los de [raiz], por nombre y comprobados también entre sí."""
    try:
        carpetas_ = sorted(e.path for e in os.scandir(raiz) if not e.name.startswith("."))
    except OSError as error:
        raise Fallo(f"no se puede leer {raiz}: {error.strerror}") from None
    for carpeta in carpetas_:
        exigir(os.path.isdir(carpeta) and not os.path.islink(carpeta), f"{carpeta} no es la carpeta de un port")
    ports = [Port(c) for c in carpetas_]
    exigir(ports, f"no hay ningún port en {raiz}")
    revisar_conjunto([(p.nombre, list(p.archivos), p.comandos) for p in ports])
    return ports
