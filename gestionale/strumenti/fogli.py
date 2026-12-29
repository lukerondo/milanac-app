#!/usr/bin/env python3
"""Dai pacchetti del gestionale (o da un filmato) alle immagini da guardare.

    fogli.py apri CARTELLA pacchetto.zip...     estrae i fotogrammi e dice che partita e'
    fogli.py apri CARTELLA filmato.mp4 [--ogni 2] [--da 0:00] [--a 20:00]     serve ffmpeg
    fogli.py foglio CARTELLA [--da 0:00] [--a 20:00] [--griglia 3x3] [--ogni 1]
    fogli.py zoom CARTELLA 12:34 [--area X,Y,L,A] [--largo 1600]

CARTELLA va scelta fuori dal repository, che e' pubblico: dentro finiscono immagini e nomi veri.
Una cartella nuova per ogni filmato: le immagini di due filmati hanno gli stessi nomi.
Un foglio 3x3 mostra 18 secondi di gioco; "zoom" apre un fotogramma intero, o una sua parte ingrandita
(X,Y,L,A da 0 a 100, in percentuale), per leggere nomi, numeri e statistiche.
"""
import argparse
import json
import pathlib
import re
import shutil
import subprocess
import sys
import zipfile

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("Serve Pillow: python3 -m pip install pillow")

REPO = pathlib.Path(__file__).resolve().parent.parent.parent
FOTOGRAMMA = re.compile(r"^f_(\d+\.\d\d)\.(webp|png|jpg)$")
MASSIMO = 40 * 1024 * 1024  # un'immagine piu' grande di cosi' non viene dal gestionale


def secondi(testo: str) -> float:
    if not re.fullmatch(r"\d+(:\d{1,2}){0,2}(\.\d+)?", testo):
        sys.exit(f"Tempo non chiaro: {testo} (per esempio 12:34)")
    totale = 0.0
    for pezzo in testo.split(":"):
        totale = totale * 60 + float(pezzo)
    return totale


def tempo(s: float) -> str:
    return f"{int(s) // 60}:{int(s) % 60:02d}"


def fotogrammi(cartella: pathlib.Path, da=None, a=None):
    trovati = []
    for f in (cartella / "fotogrammi").iterdir():
        m = FOTOGRAMMA.match(f.name)
        if m and (da is None or float(m[1]) >= da) and (a is None or float(m[1]) <= a):
            trovati.append((float(m[1]), f))
    if not trovati:
        sys.exit("Nessun fotogramma in questo tratto")
    return sorted(trovati)


def un_solo_filmato(o):
    """Le immagini si chiamano come i secondi: due filmati nella stessa cartella si coprirebbero a vicenda."""
    nomi = set()
    for origine in o.file:
        if origine.suffix.lower() == ".zip":
            with zipfile.ZipFile(origine) as z:
                nomi.add(json.loads(z.read("partita.json")).get("video") if "partita.json" in z.namelist() else origine.name)
        else:
            nomi.add(origine.name)
    gia = o.cartella / "partita.json"
    if gia.exists():
        nomi.add(json.loads(gia.read_text(encoding="utf-8")).get("video"))
    if len(nomi) > 1:
        sys.exit("Filmati diversi nella stessa cartella: " + ", ".join(sorted(map(str, nomi))) + ". Usa una cartella nuova per ogni filmato.")


def apri(o):
    un_solo_filmato(o)
    dove = o.cartella / "fotogrammi"
    dove.mkdir(parents=True, exist_ok=True)
    schede = {}
    for origine in o.file:
        if origine.suffix.lower() != ".zip":
            da_filmato(origine, dove, o)
            (o.cartella / "partita.json").write_text(json.dumps({"video": origine.name}, ensure_ascii=False), encoding="utf-8")
            continue
        with zipfile.ZipFile(origine) as z:
            for voce in z.infolist():
                # Solo i nomi che scrive il gestionale: nient'altro esce dallo zip.
                if FOTOGRAMMA.match(voce.filename) and voce.file_size < MASSIMO:
                    (dove / voce.filename).write_bytes(z.read(voce))
                elif voce.filename == "partita.json":
                    scheda = json.loads(z.read(voce))
                    schede[scheda.get("parte", 1)] = scheda
    if schede:
        scheda = schede[min(schede)]
        (o.cartella / "partita.json").write_text(json.dumps(scheda, ensure_ascii=False, indent=1), encoding="utf-8")
        p = scheda.get("partita", {})
        print(f"{p.get('squadra') or 'squadra da chiedere'} - {p.get('avversario') or 'avversario da chiedere'}, {p.get('data')}, {p.get('partita') or 'tipo da chiedere'}")
        print(f"Filmato {scheda.get('video')}, da {tempo(scheda.get('da', 0))} a {tempo(scheda.get('a', 0))}, una immagine ogni {scheda.get('passo')} s, {scheda.get('larghezza')}x{scheda.get('altezza')}")
        mancano = [n for n in range(1, scheda.get("parti", 1) + 1) if n not in schede]
        if mancano:
            print(f"ATTENZIONE: mancano le parti {mancano} su {scheda['parti']}")
        print(f"In rosa: {len(scheda.get('rosa', []))} giocatori")
        if scheda.get("id"):
            print(f"Id dell'analisi: {scheda['id']}")
    tutti = fotogrammi(o.cartella)
    print(f"{len(tutti)} fotogrammi, da {tempo(tutti[0][0])} a {tempo(tutti[-1][0])}")


def da_filmato(filmato, dove, o):
    if not shutil.which("ffmpeg"):
        sys.exit("Per un filmato serve ffmpeg")
    da = secondi(o.da) if o.da else 0
    comando = ["ffmpeg", "-v", "error", "-ss", str(da)]
    if o.a:
        comando += ["-t", str(secondi(o.a) - da)]
    prova = dove / "tmp"
    prova.mkdir(exist_ok=True)
    subprocess.run([*comando, "-i", str(filmato), "-vf", f"fps=1/{o.ogni}:round=up,scale='min(1920,iw)':-2", "-q:v", "3", str(prova / "%06d.jpg")], check=True)
    for i, f in enumerate(sorted(prova.iterdir())):
        f.rename(dove / f"f_{da + i * o.ogni:08.2f}.jpg")
    prova.rmdir()


def scritta(largo):
    for nome in ("DejaVuSans-Bold.ttf", "Arial.ttf"):
        try:
            return ImageFont.truetype(nome, max(14, largo // 26))
        except OSError:
            pass
    return ImageFont.load_default(max(14, largo // 26))


def foglio(o):
    colonne, righe = (int(n) for n in o.griglia.split("x"))
    scelti = fotogrammi(o.cartella, o.da and secondi(o.da), o.a and secondi(o.a))[:: o.ogni]
    uscita = o.cartella / "fogli"
    uscita.mkdir(exist_ok=True)
    largo = 1920 // colonne
    with Image.open(scelti[0][1]) as prima:
        alto = round(largo * prima.height / prima.width)
    # Mai oltre 2000 punti per lato: piu' grandi verrebbero rimpicciolite prima di essere lette.
    if alto * righe > 1990:
        largo = int(largo * 1990 / (alto * righe))
        alto = 1990 // righe
    carattere = scritta(largo)
    for i in range(0, len(scelti), colonne * righe):
        gruppo = scelti[i : i + colonne * righe]
        tela = Image.new("RGB", (largo * colonne, alto * -(-len(gruppo) // colonne)))
        penna = ImageDraw.Draw(tela)
        for n, (t, f) in enumerate(gruppo):
            x, y = n % colonne * largo, n // colonne * alto
            with Image.open(f) as im:
                tela.paste(im.convert("RGB").resize((largo, alto), Image.LANCZOS), (x, y))
            riquadro = penna.textbbox((x + 6, y + alto - carattere.size - 10), tempo(t), font=carattere)
            penna.rectangle((riquadro[0] - 5, riquadro[1] - 4, riquadro[2] + 5, riquadro[3] + 4), fill=(0, 0, 0))
            penna.text((x + 6, y + alto - carattere.size - 10), tempo(t), font=carattere, fill=(255, 224, 120))
        nome = uscita / f"foglio_{gruppo[0][0]:07.1f}.jpg"
        tela.save(nome, quality=82)
        print(f"{nome}  {tempo(gruppo[0][0])}-{tempo(gruppo[-1][0])}")


def zoom(o):
    voluto = secondi(o.tempo)
    t, f = min(fotogrammi(o.cartella), key=lambda x: abs(x[0] - voluto))
    uscita = o.cartella / "zoom"
    uscita.mkdir(exist_ok=True)
    with Image.open(f) as im:
        im = im.convert("RGB")
        if o.area:
            x, y, l, a = (float(n) / 100 for n in o.area.split(","))
            im = im.crop((round(x * im.width), round(y * im.height), round(min(1, x + l) * im.width), round(min(1, y + a) * im.height)))
        largo = min(o.largo, 1990)
        im = im.resize((largo, round(im.height * largo / im.width)), Image.LANCZOS)
        nome = uscita / f"zoom_{t:07.1f}{'_' + o.area.replace(',', '-') if o.area else ''}.jpg"
        im.save(nome, quality=90)
    print(f"{nome}  {tempo(t)}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    c = p.add_subparsers(dest="cosa", required=True)
    for nome, funzione in (("apri", apri), ("foglio", foglio), ("zoom", zoom)):
        s = c.add_parser(nome)
        s.set_defaults(fai=funzione)
        s.add_argument("cartella", type=pathlib.Path)
        if nome == "apri":
            s.add_argument("file", type=pathlib.Path, nargs="+")
            s.add_argument("--ogni", type=float, default=2)
        if nome in ("apri", "foglio"):
            s.add_argument("--da")
            s.add_argument("--a")
        if nome == "foglio":
            s.add_argument("--griglia", default="3x3")
            s.add_argument("--ogni", type=int, default=1, help="uno ogni quanti fotogrammi")
        if nome == "zoom":
            s.add_argument("tempo")
            s.add_argument("--area")
            s.add_argument("--largo", type=int, default=1600)
    o = p.parse_args()
    dove = o.cartella.resolve()
    if dove == REPO or REPO in dove.parents:
        sys.exit("Scegli una cartella fuori dal repository: e' pubblico, e qui ci sono immagini e nomi veri")
    o.cartella = dove
    o.fai(o)


if __name__ == "__main__":
    main()
