#!/usr/bin/env python3
"""Il regolamento del club, dal codice dell'app alla pagina del gestionale.

L'unica copia da cambiare e' lib/features/regolamento/regolamento_2026.dart: questo script la
riscrive in chiavetta/MILANAC/app/regolamento.js. Con --check controlla soltanto (lo fa la CI).
"""
import json
import pathlib
import re
import sys

QUI = pathlib.Path(__file__).resolve().parent
ORIGINE = QUI.parents[1] / "lib/features/regolamento/regolamento_2026.dart"
DESTINO = QUI.parent / "chiavetta/MILANAC/app/regolamento.js"

STRINGA = re.compile(r"'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\"")
SEGNI = {"n": "\n", "t": "\t"}


def testo(pezzo: str) -> str:
    """Le stringhe Dart una dopo l'altra diventano una sola."""
    unite = "".join(a or b for a, b in STRINGA.findall(pezzo))
    return re.sub(r"\\(.)", lambda m: SEGNI.get(m[1], m[1]), unite)


def articoli(sorgente: str) -> list:
    inizio = sorgente.index("const regolamento2026")
    corpo = sorgente[inizio : sorgente.index("\n];", inizio)]
    corpo = "\n".join(r for r in corpo.split("\n") if not r.strip().startswith("//"))
    trovati = re.findall(r"title:\s*((?:(?:'(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\")\s*)+),\s*"
                         r"body:\s*((?:(?:'(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\")\s*)+)", corpo)
    return [{"titolo": testo(t), "testo": testo(b)} for t, b in trovati]


def pagina() -> str:
    sorgente = ORIGINE.read_text(encoding="utf-8")
    elenco = articoli(sorgente)
    assert len(elenco) == sorgente.count("\n    title:"), "articoli persi per strada"
    righe = ",\n".join("  " + json.dumps(a, ensure_ascii=False) for a in elenco)
    return ("/* Scritto da strumenti/regolamento.py a partire dal regolamento dell'app: non cambiarlo a mano.\n"
            "   Per usarne un altro basta un file regolamento.txt nella cartella Regolamento. */\n"
            f"window.MILANAC_REGOLAMENTO = [\n{righe},\n];\n")


if __name__ == "__main__":
    nuova = pagina()
    if "--check" in sys.argv:
        if DESTINO.read_text(encoding="utf-8") != nuova:
            sys.exit("Il regolamento del gestionale non e' quello dell'app: lancia strumenti/regolamento.py")
        print("Regolamento uguale a quello dell'app")
    else:
        DESTINO.write_text(nuova, encoding="utf-8", newline="\n")
        print(f"Scritto {DESTINO.name}: {len(articoli(ORIGINE.read_text(encoding='utf-8')))} articoli")
