"""Tests de las herramientas:  python3 tools/pruebas/pruebas.py

casos.json son valores que la app acepta o rechaza; se han contrastado con su código.
"""
import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

AQUI = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(AQUI)
sys.path.insert(0, TOOLS)

import comprobar  # noqa: E402
import empaquetar  # noqa: E402
import firma  # noqa: E402
import firmar  # noqa: E402
import paquete  # noqa: E402
import reglas  # noqa: E402

FECHA = "2026-12-24T00:00:00Z"
CLAVE = "solo para tests"


class Base(unittest.TestCase):
    def setUp(self):
        temporal = tempfile.TemporaryDirectory()
        self.addCleanup(temporal.cleanup)
        self.raiz = temporal.name
        self.ports = os.path.join(self.raiz, "ports")

    def escribir(self, ruta, datos):
        ruta = os.path.join(self.raiz, ruta)
        os.makedirs(os.path.dirname(ruta), exist_ok=True)
        with open(ruta, "wb") as archivo:
            archivo.write(datos if isinstance(datos, bytes) else datos.encode())
        return ruta

    def port(self, nombre="demo", destino=None, contenido="echo hola\n", quitar=(), **campos):
        """Un port correcto, con los cambios que se pidan."""
        destino = destino or f".local/share/{nombre}/x.sh"
        datos = {
            "schema": 1, "name": nombre, "version": "1.0", "revision": 1, "type": "home_overlay",
            "summary": "Demo", "license": "MIT", "min_app": 7,
            "files": [{"from": "LICENSE", "to": f".local/share/{nombre}/LICENSE"}, {"from": "x.sh", "to": destino}],
            "commands": {f"{nombre}-x": destino}, **campos,
        }
        for clave in quitar:
            del datos[clave]
        self.escribir(f"ports/{nombre}/LICENSE", "texto")
        self.escribir(f"ports/{nombre}/x.sh", contenido)
        self.escribir(f"ports/{nombre}/Portfile", json.dumps(datos))

    def leer(self):
        return reglas.leer_ports(self.ports)

    def rechaza(self, mensaje, funcion=None):
        with self.assertRaises(reglas.Fallo) as caso:
            (funcion or self.leer)()
        self.assertIn(mensaje, str(caso.exception))


class Portfiles(Base):
    def test_casos_compartidos_con_la_app(self):
        with open(os.path.join(AQUI, "casos.json"), encoding="utf-8") as archivo:
            casos = json.load(archivo)
        valido = {
            "name": reglas.es_nombre, "version": reglas.es_version, "license": reglas.es_licencia,
            "summary": lambda v: reglas.es_texto(v, 200), "homepage": reglas.es_web, "revision": reglas.es_entero,
            "path": lambda v: reglas.es_ruta("home/" + v) and not reglas.es_reservada(v),
        }
        self.assertEqual(valido.keys(), casos.keys())
        for campo, valores in casos.items():
            for esperado in ("si", "no"):
                for valor in valores[esperado]:
                    with self.subTest(campo=campo, valor=valor):
                        self.assertEqual(valido[campo](valor), esperado == "si")

    def test_correcto(self):
        self.port()
        self.assertEqual([p.nombre for p in self.leer()], ["demo"])

    def test_campos(self):
        for clave in ("name", "version", "revision", "type", "summary", "license", "min_app"):
            with self.subTest(clave):
                self.port(quitar=[clave])
                self.rechaza(f"«{clave}»")
        self.port(comands={})
        self.rechaza("campos desconocidos")
        self.port(schema=True)
        self.rechaza("«schema»")
        self.port(type="otro")
        self.rechaza("«type»")
        self.port(name="otro")
        self.rechaza("la carpeta debe llamarse")

    def test_json(self):
        self.port()
        for datos, mensaje in ((b"{", "JSON"), (b'{"schema":1,"schema":1}', "repetidas"), (b"\xff", "UTF-8"),
                               (b"[" * 100_000, "JSON"), (b"[]", "«schema»")):
            with self.subTest(datos[:20]):
                self.escribir("ports/demo/Portfile", datos)
                self.rechaza(mensaje)

    def test_archivos(self):
        licencia = {"from": "LICENSE", "to": "a/LICENSE"}
        for files, mensaje in (
            ([], "entre 1 y"), ("x", "«files»"), ([{"from": "../x", "to": "a"}], "«files»"),
            ([licencia, {"from": "x.sh", "to": "a/LICENSE"}], "dos archivos"),
            ([licencia, {"from": "x.sh", "to": "a"}], "archivo y carpeta"),
            ([licencia, {"from": "x.sh", "to": ".local/bin/x"}], "reservado"),
            ([licencia, {"from": "nada", "to": "b"}], "no existe"),
            ([licencia, {"from": "x.sh", "to": 3}], "«files»"),
            ([{"from": "x.sh", "to": "a"}], "licencia"),
            ([{"from": "LICENSE", "to": f"a/{n}"} for n in range(10_001)], "entre 1 y"),
        ):
            with self.subTest(mensaje, files=files[:2]):
                self.port(files=files, commands={})
                self.rechaza(mensaje)

    def test_carpetas(self):
        self.escribir("ports/demo/src/a.lua", "a")
        self.escribir("ports/demo/src/b/c.lua", "c")
        licencia = {"from": "LICENSE", "to": "LICENSE"}
        self.port(files=[licencia, {"from": "src/", "to": "x/y/"}], commands={})
        self.assertEqual(list(self.leer()[0].archivos), ["LICENSE", "x/y/a.lua", "x/y/b/c.lua"])
        for origen, destino, mensaje in (("src/", "x", "las dos con /"), ("nada/", "x/", "no hay archivos"),
                                         ("src//", "x/", "«files»"), ("/", "x/", "«files»"), ("../", "x/", "«files»"),
                                         ("src/", "/", "no válida"), ("src/", ".ssh/", "reservado")):
            with self.subTest(origen=origen, destino=destino):
                self.port(files=[licencia, {"from": origen, "to": destino}], commands={})
                self.rechaza(mensaje)
        os.symlink("/etc", os.path.join(self.ports, "demo/src/enlace"))
        self.port(files=[licencia, {"from": "src/", "to": "x/"}], commands={})
        self.rechaza("enlaces")

    def test_enlaces(self):
        self.port()
        os.remove(os.path.join(self.ports, "demo/x.sh"))
        os.symlink("LICENSE", os.path.join(self.ports, "demo/x.sh"))
        self.rechaza("enlaces")

    def test_contenido(self):
        for contenido, mensaje in ((b"\x7fELF\x02", "no lo permite"), (b"a\r\nb", "Unix"), (b"a\0", "Unix")):
            with self.subTest(mensaje):
                self.port(contenido=contenido)
                self.rechaza(mensaje)

    def test_nativos(self):
        def elf(bits=2, orden=1, tipo=3, maquina=183):
            return b"\x7fELF" + bytes([bits, orden, 1]) + bytes(9) + bytes([tipo, 0, maquina, 0]) + bytes(40)

        self.port(contenido=elf(), type="native_overlay", min_app=8)
        self.assertEqual(self.leer()[0].nombre, "demo")
        for malo in (elf(bits=1), elf(orden=2), elf(tipo=2), elf(maquina=62), elf()[:19]):
            with self.subTest(malo):
                self.port(contenido=malo, type="native_overlay", min_app=8)
                self.rechaza("arm64")
        self.port(contenido=elf(), type="native_overlay", min_app=7)
        self.rechaza("«min_app» 8")
        self.port(type="otro")
        self.rechaza("«type»")

    def test_comandos(self):
        destino = ".local/share/demo/x.sh"
        for comandos, mensaje in (({"nvim": destino}, "de la app"), ({"ls": destino}, "Android"),
                                  ({"A": destino}, "no válido"), ({"a": "b"}, "no apunta"), ({"a": [1]}, "no apunta"),
                                  ([], "no es un objeto")):
            with self.subTest(mensaje):
                self.port(commands=comandos)
                self.rechaza(mensaje)

    def test_choques_entre_ports(self):
        self.port("uno")
        self.port("dos", destino=".local/share/uno/x.sh")
        self.rechaza("instalan ~/")
        self.port("dos", commands={"uno-x": ".local/share/dos/x.sh"})
        self.rechaza("tienen el comando")
        self.port("dos", destino=".local/share/uno/x.sh/y", commands={})
        self.rechaza("es un archivo de uno y una carpeta de dos")


class ConLlaves(Base):
    @classmethod
    def setUpClass(cls):
        cls.llaves = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.llaves.cleanup)
        os.environ["AURX_CLAVE"] = CLAVE
        cls.addClassCleanup(os.environ.pop, "AURX_CLAVE")
        cls.privada, cls.publica = cls.crear("buena")
        cls.otra, cls.otra_publica = cls.crear("otra")

    @classmethod
    def crear(cls, nombre):
        privada, publica = (os.path.join(cls.llaves.name, nombre + fin) for fin in (".pem", ".pub"))
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-aes-256-cbc", "-pass", "env:AURX_CLAVE",
                        "-out", privada], check=True)
        der = subprocess.run(["openssl", "pkey", "-in", privada, "-passin", "env:AURX_CLAVE", "-pubout", "-outform",
                              "DER"], check=True, capture_output=True).stdout
        with open(publica, "w", encoding="ascii") as archivo:
            archivo.write(firma.linea("aurx-key-v1", der[-32:], der[-32:]))
        return privada, publica


class Publicacion(ConLlaves):
    def publicar(self, nombre, anterior=None):
        """Empaqueta como desde la terminal, firma y comprueba. Devuelve la carpeta."""
        salida = os.path.join(self.raiz, nombre)
        anterior = os.path.join(self.raiz, anterior) if anterior else None
        resultado = empaquetar.preparar(self.leer(), anterior, FECHA)
        if resultado is None:
            return None
        for ruta, datos in [*resultado[1].items(), ("index.json", resultado[0])]:
            self.escribir(f"{nombre}/{ruta}", datos)
        firmar.firmar(os.path.join(salida, "index.json"), self.privada, self.publica)
        comprobar.comprobar(salida, self.publica, anterior)
        return salida

    def comprueba(self, carpeta, anterior=None, publica=None):
        return lambda: comprobar.comprobar(os.path.join(self.raiz, carpeta), publica or self.publica,
                                           anterior and os.path.join(self.raiz, anterior))

    def indice(self, carpeta):
        with open(os.path.join(self.raiz, carpeta, "index.json"), encoding="utf-8") as archivo:
            return json.load(archivo)

    def test_ciclo(self):
        self.port()
        self.port("fijo")
        self.publicar("v1")
        self.assertEqual(self.indice("v1")["serial"], 1)
        self.assertIsNone(self.publicar("igual", "v1"))

        self.port(contenido="echo adios\n")
        self.rechaza("sube «revision»", lambda: self.publicar("mal", "v1"))
        self.port(summary="Otro")
        self.rechaza("cambió su Portfile", lambda: self.publicar("mal", "v1"))

        self.port(contenido="echo adios\n", revision=2)
        self.publicar("v2", "v1")
        self.assertEqual(self.indice("v2")["serial"], 2)
        self.assertEqual(sorted(os.listdir(os.path.join(self.raiz, "v2/packages"))),
                         ["demo-1.0-1.zip", "demo-1.0-2.zip", "fijo-1.0-1.zip"])

        # Retirar un port lo quita del índice, pero no sus ZIP.
        shutil.rmtree(os.path.join(self.ports, "demo"))
        with contextlib.redirect_stdout(io.StringIO()) as salida:
            self.publicar("v3", "v2")
        self.assertIn("demo deja de estar", salida.getvalue())
        self.assertEqual([p["name"] for p in self.indice("v3")["packages"]], ["fijo"])
        # Y una versión retirada no puede volver con otro contenido.
        self.port(contenido="echo otra cosa\n")
        self.rechaza("ya está publicado", lambda: self.publicar("mal", "v3"))
        self.rechaza("serial no crece", self.comprueba("v1", "v2"))

    def test_no_se_regeneran_los_zip(self):
        """Los de otra versión de zlib tienen otros bytes: se conservan."""
        self.port()
        self.publicar("v1")
        original = paquete.crear
        self.addCleanup(setattr, paquete, "crear", original)
        paquete.crear = lambda archivos: self.fail("se regeneró un ZIP publicado")
        self.assertIsNone(self.publicar("v2", "v1"))

    def test_zip_reproducible(self):
        self.port()
        port, = self.leer()
        self.assertEqual(paquete.crear(port.archivos), paquete.crear(dict(reversed(port.archivos.items()))))

    def test_manipulaciones(self):
        self.port()
        carpeta = self.publicar("v1")
        self.rechaza("firma", self.comprueba("v1", publica=self.otra_publica))
        self.rechaza("no corresponde", lambda: firmar.firmar(os.path.join(carpeta, "index.json"), self.otra, self.publica))
        self.escribir("v1/index.json", reglas.leer_bytes(os.path.join(carpeta, "index.json")) + b" ")
        self.rechaza("firma", self.comprueba("v1"))

    def test_zip_cambiado(self):
        self.port()
        carpeta = self.publicar("v1")
        zip_ = os.path.join(carpeta, "packages/demo-1.0-1.zip")
        self.escribir("v1/packages/demo-1.0-1.zip", reglas.leer_bytes(zip_) + b"x")
        self.rechaza("no es el que dice el índice", self.comprueba("v1"))
        self.rechaza("está dañado", lambda: self.publicar("v2", "v1"))
        os.remove(zip_)
        self.rechaza("falta packages/", self.comprueba("v1"))

    def test_anterior_perdido(self):
        self.port()
        self.publicar("v1")
        self.port(revision=2)
        self.publicar("v2", "v1")
        os.remove(os.path.join(self.raiz, "v2/packages/demo-1.0-1.zip"))
        self.rechaza("ha cambiado o falta", self.comprueba("v2", "v1"))

    def test_llave_sin_cifrar(self):
        self.port()
        carpeta = self.publicar("v1")
        llave = os.path.join(self.raiz, "abierta.pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", llave], check=True)
        self.rechaza("cifrada", lambda: firmar.firmar(os.path.join(carpeta, "index.json"), llave, self.publica))

    def test_zip_no_permitido(self):
        def zip_(nombre, modo=0o100644):
            salida = io.BytesIO()
            with zipfile.ZipFile(salida, "w") as archivo:
                info = zipfile.ZipInfo(nombre)
                info.external_attr = modo << 16
                archivo.writestr(info, b"x")
            return salida.getvalue()

        self.assertEqual(paquete.leer(zip_("home/a"), "z"), {"a": b"x"})
        for datos in (zip_("a"), zip_("home/../a"), zip_("home/.ssh/a"), zip_("home/a/"), zip_("home/a", 0o120777),
                      zip_("home/a")[:-5], b"", zip_("home/a").replace(b"x", b"y", 1)):
            with self.subTest(datos[:60]):
                self.assertRaises(reglas.Fallo, paquete.leer, datos, "z")


class Ordenes(Base):
    def orden(self, nombre, *argumentos):
        return subprocess.run([sys.executable, os.path.join(TOOLS, nombre), "--ports", self.ports, *argumentos],
                              capture_output=True, text=True)

    def test_empaquetar(self):
        self.port()
        v1, v2 = os.path.join(self.raiz, "v1"), os.path.join(self.raiz, "v2")
        self.assertEqual(self.orden("empaquetar.py", "--salida", v1).returncode, 2)  # ni --nuevo ni --anterior
        self.assertEqual(self.orden("empaquetar.py", "--salida", v1, "--nuevo").returncode, 0)
        self.assertEqual(self.orden("empaquetar.py", "--salida", v1, "--nuevo").returncode, 1)  # ya existe
        self.assertEqual(self.orden("empaquetar.py", "--salida", v2, "--anterior", v1).returncode, 3)
        self.assertFalse(os.path.exists(v2))

    def test_validar_y_probar(self):
        self.port()
        self.assertEqual(self.orden("validar.py").returncode, 0)
        self.assertIn("no pruebas", self.orden("probar.py").stderr)
        self.escribir("ports/demo/pruebas/a.sh", '[ "$(demo-x)" = hola ]')
        self.assertEqual(self.orden("probar.py").returncode, 0)
        self.escribir("ports/demo/pruebas/b.sh", "exit 1")
        self.assertEqual(self.orden("probar.py").returncode, 1)
        self.port(license="Libre como el viento")
        resultado = self.orden("validar.py")
        self.assertEqual(resultado.returncode, 1)
        self.assertNotIn("Traceback", resultado.stderr)


class EnLaCI(ConLlaves):
    """Los pasos de publicar.yml, con un origin en disco y una llave de prueba."""

    def setUp(self):
        super().setUp()
        self.origen, self.copia = os.path.join(self.raiz, "origen.git"), os.path.join(self.raiz, "copia")
        self.git("init", "--quiet", "--bare", self.origen)
        self.git("init", "--quiet", "-b", "main", self.copia)
        self.git("-C", self.copia, "remote", "add", "origin", self.origen)
        shutil.copytree(TOOLS, os.path.join(self.copia, "tools"), ignore=shutil.ignore_patterns("__pycache__"))
        self.ports = os.path.join(self.copia, "ports")
        os.symlink("copia/ports", os.path.join(self.raiz, "ports"))
        self.vez = 0

    def git(self, *argumentos):
        return subprocess.run(["git", *argumentos], check=True, capture_output=True, text=True).stdout

    def paso(self, nombre, *argumentos, codigo=0, **entorno):
        resultado = subprocess.run([os.path.join(self.copia, "tools/ci", nombre), *argumentos], cwd=self.copia,
                                   env={**os.environ, **entorno}, capture_output=True, text=True)
        self.assertEqual(resultado.returncode, codigo, resultado.stdout + resultado.stderr)
        return resultado.stdout + resultado.stderr

    def preparar(self, primera="false", codigo=0):
        """La carpeta y lo que escribe en GITHUB_OUTPUT."""
        self.vez += 1
        sitio, salida = os.path.join(self.raiz, f"sitio{self.vez}"), self.escribir(f"salida{self.vez}", "")
        self.paso("preparar.sh", sitio, primera, codigo=codigo, GITHUB_OUTPUT=salida)
        return sitio, reglas.leer_bytes(salida).decode().split()

    def firmar(self, sitio):
        self.paso("firmar.sh", sitio, self.publica, AURX_LLAVE=reglas.leer_bytes(self.privada).decode())

    def servido(self):
        return self.git("-C", self.origen, "ls-tree", "-r", "--name-only", "publicado").split()

    def test_publicaciones(self):
        os.makedirs(self.ports)
        self.port()
        # Sin la rama no se empieza de cero si nadie lo pide.
        self.assertEqual(self.preparar()[1], ["cambios=false", "servido=false"])
        sitio, salida = self.preparar("true")
        self.assertEqual(salida, ["cambios=true", "servido=false"])
        self.assertIn("no se puede leer", self.paso("guardar.sh", sitio, self.publica, codigo=1))  # sin firmar
        self.firmar(sitio)
        self.paso("guardar.sh", sitio, self.publica)
        self.assertEqual(self.servido(), ["index.json", "index.json.sig", "packages/demo-1.0-1.zip"])

        self.assertEqual(self.preparar()[1], ["cambios=false", "servido=true"])
        self.preparar("true", codigo=1)

        self.port(revision=2, contenido="echo dos\n")
        sitio, salida = self.preparar()
        self.assertEqual(salida, ["cambios=true", "servido=true"])
        self.firmar(sitio)
        self.paso("guardar.sh", sitio, self.publica)
        self.assertEqual(self.servido(), ["index.json", "index.json.sig", "packages/demo-1.0-1.zip",
                                          "packages/demo-1.0-2.zip"])
        self.assertEqual(self.git("-C", self.origen, "log", "--format=%s", "publicado").splitlines(),
                         ["Publicar el índice 2", "Publicar el índice 1"])
        # Repetir una publicación ya hecha no cambia nada.
        self.assertIn("serial no crece", self.paso("guardar.sh", sitio, self.publica, codigo=1))
        # Lo servido es, byte a byte, lo firmado.
        final = os.path.join(self.raiz, "final")
        self.paso("publicado.sh", final)
        comprobar.comprobar(final, self.publica)
        self.assertEqual(self.git("-C", self.copia, "status", "--short"), "?? ports/\n?? tools/\n")

    def test_sin_conexion_no_es_un_repositorio_nuevo(self):
        os.makedirs(self.ports)
        self.port()
        shutil.rmtree(self.origen)
        self.preparar("true", codigo=1)

    def test_llave_o_clave_equivocadas(self):
        os.makedirs(self.ports)
        self.port()
        sitio, _ = self.preparar("true")
        self.paso("firmar.sh", sitio, self.publica, codigo=1, AURX_LLAVE=reglas.leer_bytes(self.otra).decode())
        self.paso("firmar.sh", sitio, self.publica, codigo=1, AURX_CLAVE="mala",
                  AURX_LLAVE=reglas.leer_bytes(self.privada).decode())
        self.assertFalse(os.path.exists(os.path.join(sitio, "index.json.sig")))


if __name__ == "__main__":
    unittest.main()
