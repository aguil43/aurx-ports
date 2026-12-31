"""Comprueba una carpeta lista para servir, como lo haría la app: firma, índice, hashes y contenido.

    python3 tools/comprobar.py <carpeta> --publica <llave.pub> [--anterior <publicado>]

Con --anterior exige además que el serial haya crecido y que ningún ZIP publicado cambie o falte.
"""
import argparse
import hashlib
import os
import sys

import firma
import paquete
import reglas
from empaquetar import zips_publicados
from reglas import exigir


def comprobar(carpeta, publica, anterior=None):
    datos = reglas.leer_bytes(os.path.join(carpeta, "index.json"))
    llave = firma.leer_publica(reglas.leer_bytes(publica).decode("ascii", "replace"))
    texto = reglas.leer_bytes(os.path.join(carpeta, "index.json.sig")).decode("ascii", "replace")
    exigir(firma.verifica(datos, texto, llave), "la firma del índice no es válida")
    indice = reglas.leer_indice(datos)
    zips = zips_publicados(carpeta)
    conjunto = []
    for entrada in indice["packages"]:
        ruta, archivo = entrada["archive"]["path"], entrada["archive"]
        exigir(ruta in zips, f"falta {ruta}")
        exigir(len(zips[ruta]) == archivo["size"] and hashlib.sha256(zips[ruta]).hexdigest() == archivo["sha256"],
               f"{ruta} no es el que dice el índice")
        contenido = paquete.leer(zips[ruta], ruta)
        comandos = entrada.get("commands", {})
        reglas.revisar_comandos(comandos, contenido, ruta)
        reglas.revisar_contenido(contenido, comandos, ruta, entrada["type"])
        exigir(sum(map(len, contenido.values())) == archivo["installed_size"], f"{ruta}: «installed_size» no cuadra")
        conjunto.append((entrada["name"], list(contenido), comandos))
    reglas.revisar_conjunto(conjunto)
    if anterior is not None:
        previo = reglas.leer_indice(reglas.leer_bytes(os.path.join(anterior, "index.json")))
        exigir(indice["repository"] == previo["repository"], "es otro repositorio")
        exigir(indice["serial"] > previo["serial"], "el serial no crece")
        for ruta, contenido in zips_publicados(anterior).items():
            exigir(zips.get(ruta) == contenido, f"{ruta} ya estaba publicado y ha cambiado o falta")
    return indice


def main():
    parser = argparse.ArgumentParser(description="Comprueba un repositorio firmado.")
    parser.add_argument("carpeta")
    parser.add_argument("--publica", required=True)
    parser.add_argument("--anterior")
    args = parser.parse_args()
    indice = comprobar(args.carpeta, args.publica, args.anterior)
    print(f"{indice['repository']}, serial {indice['serial']}: {len(indice['packages'])} paquete(s), todo correcto")


if __name__ == "__main__":
    try:
        main()
    except reglas.Fallo as fallo:
        sys.exit(f"comprobar: {fallo}")
