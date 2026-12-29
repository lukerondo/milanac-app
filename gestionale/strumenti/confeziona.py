#!/usr/bin/env python3
"""Fa lo zip da estrarre sulla chiavetta: il programma, l'esempio e le cartelle vuote.

    python3 gestionale/strumenti/confeziona.py [cartella di uscita]
"""
import pathlib
import sys
import zipfile

RADICE = pathlib.Path(__file__).resolve().parent.parent / "chiavetta"
CARTELLE = ["Dati", "Regolamento", "Resoconti", "Rosa", "Tattiche", "Video"]
WINDOWS = {".bat", ".txt"}  # a capo come li vuole Windows, qualunque sia il sistema che fa lo zip
NOME = "MILANAC gestionale.zip"


def file_da_mettere():
    for f in sorted(RADICE.rglob("*")):
        if not f.is_file():
            continue
        dentro = f.relative_to(RADICE)
        if len(dentro.parts) > 2 and dentro.parts[1] in CARTELLE:
            sys.exit(f"{dentro} non e' del programma: lo zip non deve contenere dati veri")
        yield f, dentro


def fai(uscita: pathlib.Path) -> pathlib.Path:
    uscita.mkdir(parents=True, exist_ok=True)
    zip_ = uscita / NOME
    with zipfile.ZipFile(zip_, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for c in CARTELLE:
            z.writestr(zipfile.ZipInfo(f"MILANAC/{c}/", date_time=(2026, 1, 1, 0, 0, 0)), b"")
        for f, dentro in file_da_mettere():
            dati = f.read_bytes()
            if f.suffix in WINDOWS:
                dati = dati.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
            z.writestr(dentro.as_posix(), dati)
    return zip_


if __name__ == "__main__":
    fatto = fai(pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "."))
    print(f"{fatto} ({fatto.stat().st_size / 1024 / 1024:.1f} MB)")
