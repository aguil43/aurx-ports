"""Comprueba todos los ports, sin ejecutar nada suyo ni escribir nada.

    python3 tools/validar.py
"""
import argparse
import os
import sys

import reglas

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    parser = argparse.ArgumentParser(description="Comprueba los ports con las reglas de la app.")
    parser.add_argument("--ports", default=os.path.join(RAIZ, "ports"))
    args = parser.parse_args()
    ports = reglas.leer_ports(args.ports)
    for port in ports:
        print(f"{port.nombre} {port.datos['version']}-{port.datos['revision']}: {len(port.archivos)} archivos, correcto")


if __name__ == "__main__":
    try:
        main()
    except reglas.Fallo as fallo:
        sys.exit(f"validar: {fallo}")
