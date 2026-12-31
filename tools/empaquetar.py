"""Prepara en una carpeta nueva lo que se va a servir: index.json sin firmar y packages/.

    python3 tools/empaquetar.py --salida salida/sitio --nuevo                  # la primera vez
    python3 tools/empaquetar.py --salida salida/sitio --anterior <publicado>   # después

Con --anterior copia los ZIP ya publicados, que nunca se regeneran, y sube el serial en uno. Falla si un
port cambió sin subir «version» o «revision». Si no hay nada que publicar no escribe nada y sale con 3.
"""
import argparse
import datetime
import hashlib
import json
import os
import sys

import paquete
import reglas
from reglas import exigir

REPOSITORIO = "aurx-ports"
SIN_CAMBIOS = 3
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def entrada(port, zip_):
    datos = {clave: port.datos[clave] for clave in reglas.EN_INDICE if clave in port.datos}
    datos["archive"] = {
        "path": reglas.ruta_zip(port.datos),
        "sha256": hashlib.sha256(zip_).hexdigest(),
        "size": len(zip_),
        "installed_size": sum(map(len, port.archivos.values())),
    }
    if port.comandos:
        datos["commands"] = port.comandos
    return datos


def zips_publicados(carpeta):
    """Ruta en el sitio → bytes."""
    base = os.path.join(carpeta, "packages")
    exigir(os.path.isdir(base), f"no existe {base}")
    return {f"packages/{nombre}": reglas.leer_bytes(os.path.join(base, nombre)) for nombre in sorted(os.listdir(base))}


def preparar(ports, anterior, generado):
    """El índice nuevo y todos los ZIP que lo acompañan, o None si no cambia nada."""
    zips, previo = {}, None
    if anterior is not None:
        previo = reglas.leer_indice(reglas.leer_bytes(os.path.join(anterior, "index.json")))
        exigir(previo["repository"] == REPOSITORIO, f"{anterior} es de otro repositorio")
        zips = zips_publicados(anterior)
        for viejo in previo["packages"]:
            datos = zips.get(viejo["archive"]["path"])
            exigir(datos is not None and hashlib.sha256(datos).hexdigest() == viejo["archive"]["sha256"],
                   f"lo publicado está dañado: {viejo['archive']['path']}")
    publicados = {p["name"]: p for p in previo["packages"]} if previo else {}

    entradas = []
    for port in ports:
        ruta = reglas.ruta_zip(port.datos)
        if ruta not in zips:
            zips[ruta] = paquete.crear(port.archivos)
        exigir(paquete.leer(zips[ruta], ruta) == port.archivos,
               f"{port.nombre}: cambió, pero {ruta} ya está publicado; sube «revision» o «version»")
        nueva = entrada(port, zips[ruta])
        vieja = publicados.get(port.nombre)
        exigir(vieja is None or vieja["archive"]["path"] != ruta or vieja == nueva,
               f"{port.nombre}: cambió su Portfile sin subir «revision» o «version»")
        entradas.append(nueva)
    if previo and previo["packages"] == entradas:
        return None
    indice = {
        "schema": 1,
        "repository": REPOSITORIO,
        "serial": previo["serial"] + 1 if previo else 1,
        "generated": generado,
        "packages": entradas,
    }
    datos = (json.dumps(indice, ensure_ascii=False, indent=2) + "\n").encode()
    reglas.leer_indice(datos)
    for nombre in sorted(publicados.keys() - {p.nombre for p in ports}):
        print(f"Aviso: {nombre} deja de estar en el índice.")
    return datos, zips


def main():
    parser = argparse.ArgumentParser(description="Empaqueta los ports y genera index.json.")
    parser.add_argument("--ports", default=os.path.join(RAIZ, "ports"))
    parser.add_argument("--salida", required=True, help="carpeta que aún no exista")
    origen = parser.add_mutually_exclusive_group(required=True)
    origen.add_argument("--anterior", help="lo que se está sirviendo ahora")
    origen.add_argument("--nuevo", action="store_true", help="no hay nada publicado; serial 1")
    args = parser.parse_args()
    exigir(not os.path.lexists(args.salida), f"{args.salida} ya existe")

    ahora = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    resultado = preparar(reglas.leer_ports(args.ports), args.anterior, ahora)
    if resultado is None:
        print("No hay nada nuevo que publicar.")
        return SIN_CAMBIOS
    indice, zips = resultado
    os.makedirs(os.path.join(args.salida, "packages"))
    for ruta, datos in [*zips.items(), ("index.json", indice)]:
        with open(os.path.join(args.salida, ruta), "xb") as archivo:
            archivo.write(datos)
    print(f"{args.salida}: {len(zips)} ZIP y el índice, sin firmar.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except reglas.Fallo as fallo:
        sys.exit(f"empaquetar: {fallo}")
