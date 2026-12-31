"""Firma Ed25519 con openssl 3, en el formato de la app (Signature.kt):

    llave pública    aurx-key-v1 <id> <32 bytes en base64>
    index.json.sig   aurx-sig-v1 <id> <firma en base64>

El id son los primeros 16 hex del SHA-256 de la llave.
"""
import base64
import binascii
import hashlib
import os
import re
import subprocess
import tempfile

from reglas import Fallo, exigir

# Cabecera DER de una llave pública Ed25519; detrás van sus 32 bytes.
SPKI = bytes.fromhex("302a300506032b6570032100")


def identificador(llave):
    return hashlib.sha256(llave).hexdigest()[:16]


def linea(tipo, llave, datos):
    return f"{tipo} {identificador(llave)} {base64.b64encode(datos).decode()}\n"


def leer_linea(texto, tipo, tamano):
    """El id y los bytes de una línea."""
    partes = texto.removesuffix("\n").split(" ")
    exigir(len(partes) == 3 and partes[0] == tipo and re.fullmatch("[0-9a-f]{16}", partes[1]),
           f"no es una línea {tipo}")
    try:
        datos = base64.b64decode(partes[2], validate=True)
    except (binascii.Error, ValueError):
        raise Fallo(f"{tipo}: base64 no válido") from None
    exigir(len(datos) == tamano, f"{tipo}: tamaño no válido")
    return partes[1], datos


def leer_publica(texto):
    ident, llave = leer_linea(texto, "aurx-key-v1", 32)
    exigir(ident == identificador(llave), "el id de la llave pública no corresponde a su contenido")
    return llave


def verifica(datos, firma, llave):
    """Si [firma], el contenido del .sig, es de [llave] sobre [datos]."""
    ident, valor = leer_linea(firma, "aurx-sig-v1", 64)
    if ident != identificador(llave):
        return False
    with tempfile.TemporaryDirectory() as temporal:
        rutas = {}
        for nombre, contenido in (("llave", SPKI + llave), ("datos", datos), ("firma", valor)):
            rutas[nombre] = os.path.join(temporal, nombre)
            with open(rutas[nombre], "wb") as archivo:
                archivo.write(contenido)
        return subprocess.run(
            ["openssl", "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER", "-inkey", rutas["llave"],
             "-in", rutas["datos"], "-sigfile", rutas["firma"]],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
