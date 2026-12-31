"""Firma un index.json y comprueba el resultado con la llave pública esperada.

    python3 tools/firmar.py <carpeta>/index.json --llave <privada.pem> --publica <llave.pub>

La llave privada debe estar cifrada. La contraseña la pide openssl en la terminal; en la CI se toma de la
variable AURX_CLAVE. Deja index.json.sig al lado del índice solo si la firma es correcta.
"""
import argparse
import os
import subprocess
import sys
import tempfile

import firma
import reglas
from reglas import exigir


def firmar(indice, privada, publica):
    datos = reglas.leer_bytes(indice)
    reglas.leer_indice(datos)
    llave = firma.leer_publica(reglas.leer_bytes(publica).decode("ascii", "replace"))
    exigir(b"BEGIN ENCRYPTED PRIVATE KEY" in reglas.leer_bytes(privada), "la llave privada debe estar cifrada (PEM)")
    with tempfile.TemporaryDirectory() as temporal:
        copia, valor = os.path.join(temporal, "index.json"), os.path.join(temporal, "firma")
        with open(copia, "wb") as archivo:
            archivo.write(datos)
        orden = ["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", privada, "-in", copia, "-out", valor]
        if "AURX_CLAVE" in os.environ:
            orden += ["-passin", "env:AURX_CLAVE"]
        exigir(subprocess.run(orden).returncode == 0, "openssl no pudo firmar")
        texto = firma.linea("aurx-sig-v1", llave, reglas.leer_bytes(valor))
    exigir(firma.verifica(datos, texto, llave), "la llave privada no corresponde a la pública")
    with open(indice + ".sig", "w", encoding="ascii") as archivo:
        archivo.write(texto)


def main():
    parser = argparse.ArgumentParser(description="Firma un index.json.")
    parser.add_argument("indice")
    parser.add_argument("--llave", required=True, help="privada, en PEM cifrado")
    parser.add_argument("--publica", required=True, help="línea aurx-key-v1 de esa llave")
    args = parser.parse_args()
    firmar(args.indice, args.llave, args.publica)
    print(f"Firmado: {args.indice}.sig")


if __name__ == "__main__":
    try:
        main()
    except reglas.Fallo as fallo:
        sys.exit(f"firmar: {fallo}")
