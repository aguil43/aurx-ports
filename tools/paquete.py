"""Escribe y lee los ZIP de los paquetes."""
import io
import stat
import zipfile
import zlib

import reglas
from reglas import exigir


def crear(archivos):
    """El ZIP de [archivos] (destino en ~ → bytes). Con la misma zlib, siempre los mismos bytes."""
    salida = io.BytesIO()
    with zipfile.ZipFile(salida, "w") as zip_:
        for ruta, datos in sorted(archivos.items()):
            info = zipfile.ZipInfo("home/" + ruta, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            zip_.writestr(info, datos, compresslevel=9)
    datos = salida.getvalue()
    exigir(len(datos) <= reglas.MAX_PAQUETE, "el paquete pasa de 50 MB")
    return datos


def leer(datos, donde):
    """Los archivos de un ZIP ya comprobado: destino en ~ → bytes."""
    archivos, total = {}, 0
    try:
        with zipfile.ZipFile(io.BytesIO(datos)) as zip_:
            entradas = zip_.infolist()
            for info in entradas:
                tipo = stat.S_IFMT(info.external_attr >> 16)
                exigir(info.filename.startswith("home/") and not info.is_dir() and tipo in (0, stat.S_IFREG)
                       and not info.flag_bits & 1 and info.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED),
                       f"{donde}: entrada no permitida: {info.filename!r}")
                total += info.file_size
                exigir(total <= reglas.MAX_INSTALADO, f"{donde}: instalado pasa de 200 MB")
            reglas.revisar_rutas([i.filename.removeprefix("home/") for i in entradas], donde)
            for info in entradas:
                archivos[info.filename.removeprefix("home/")] = zip_.read(info)
    except (zipfile.BadZipFile, zlib.error, EOFError, NotImplementedError) as error:
        raise reglas.Fallo(f"{donde}: ZIP dañado: {error}") from None
    return archivos
