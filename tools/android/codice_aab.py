#!/usr/bin/env python3
"""Il codice versione scritto dentro un App Bundle, senza gli strumenti di Android.

  codice_aab.py app-release.aab                 lo stampa
  codice_aab.py app-release.aab 263630859       si ferma con un errore se non è quello

Google Play segnala come errore un codice molto più alto del precedente, e non accetta uno più basso:
meglio saperlo prima di mandare il file.
"""
from __future__ import annotations

import sys
import zipfile
from typing import Iterator

MANIFEST = "base/manifest/AndroidManifest.xml"


def fields(data: bytes) -> Iterator[tuple[int, int | bytes]]:
    """I campi di un messaggio protobuf: (numero, valore)."""
    i = 0

    def varint() -> int:
        nonlocal i
        value = shift = 0
        while True:
            byte = data[i]
            i += 1
            value |= (byte & 127) << shift
            shift += 7
            if byte < 128:
                return value

    while i < len(data):
        number, kind = divmod(varint(), 8)
        if kind == 0:
            yield number, varint()
        else:
            size = varint() if kind == 2 else {1: 8, 5: 4}[kind]
            yield number, data[i:i + size]
            i += size


def version_code(manifest: bytes) -> int:
    """`android:versionCode` dell'elemento <manifest>. Nel bundle il manifesto è un XmlNode di aapt2
    (Resources.proto): 1 = elemento, e lì 4 = attributo con 2 = nome e 3 = valore."""
    element = next(v for n, v in fields(manifest) if n == 1)
    for number, value in fields(element):
        if number == 4:
            attribute = dict(fields(value))
            if attribute.get(2) == b"versionCode":
                return int(attribute[3])
    raise ValueError("versionCode non trovato nel manifesto")


def main(path: str, expected: str | None = None) -> int:
    with zipfile.ZipFile(path) as bundle:
        found = version_code(bundle.read(MANIFEST))
    print(f"Codice versione: {found}")
    if expected is not None and found != int(expected):
        print(f"::error::Il codice versione è {found}, doveva essere {expected}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]))
