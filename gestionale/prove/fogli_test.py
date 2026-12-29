"""Prove di strumenti/fogli.py: python3 gestionale/prove/fogli_test.py"""
import io
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
import zipfile

from PIL import Image

STRUMENTO = pathlib.Path(__file__).resolve().parent.parent / "strumenti" / "fogli.py"


def esegui(*argomenti):
    return subprocess.run([sys.executable, str(STRUMENTO), *map(str, argomenti)], capture_output=True, text=True)


def immagine(largo=1280, alto=720):
    b = io.BytesIO()
    Image.new("RGB", (largo, alto), (10, 60, 30)).save(b, "WEBP")
    return b.getvalue()


def pacchetto(dove, parte, parti, tempi, altro=()):
    scheda = {"video": "partita.mp4", "da": 0, "a": 60, "passo": 2, "larghezza": 1280, "altezza": 720, "parte": parte, "parti": parti,
              "partita": {"squadra": "milanac", "avversario": "Prova", "data": "2026-12-29T21:48", "partita": "allenamento"}, "rosa": [{"id": "1"}]}
    with zipfile.ZipFile(dove, "w") as z:
        z.writestr("partita.json", json.dumps(scheda))
        for t in tempi:
            z.writestr(f"f_{t:08.2f}.webp", immagine())
        for nome in altro:
            z.writestr(nome, immagine())
    return dove


class Fogli(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = pathlib.Path(self.tmp.name)
        self.lavoro = self.base / "lavoro"

    def tearDown(self):
        self.tmp.cleanup()

    def test_apre_i_pacchetti_e_fa_i_fogli(self):
        uno = pacchetto(self.base / "1.zip", 1, 2, range(0, 20, 2))
        due = pacchetto(self.base / "2.zip", 2, 2, range(20, 40, 2))
        r = esegui("apri", self.lavoro, uno, due)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("20 fotogrammi, da 0:00 a 0:38", r.stdout)
        self.assertNotIn("ATTENZIONE", r.stdout)
        r = esegui("foglio", self.lavoro, "--da", "0:10", "--a", "0:30")
        self.assertEqual(r.returncode, 0, r.stderr)
        fogli = sorted((self.lavoro / "fogli").iterdir())
        self.assertEqual(len(fogli), 2)
        with Image.open(fogli[0]) as im:
            self.assertEqual(im.size, (1920, 1080))
        self.assertEqual(esegui("zoom", self.lavoro, "0:13", "--area", "50,50,50,50").returncode, 0)

    def test_dice_quali_parti_mancano(self):
        r = esegui("apri", self.lavoro, pacchetto(self.base / "2.zip", 2, 3, [0]))
        self.assertIn("mancano le parti [1, 3] su 3", r.stdout)

    def test_dallo_zip_escono_solo_i_fotogrammi(self):
        r = esegui("apri", self.lavoro, pacchetto(self.base / "1.zip", 1, 1, [0], ["../fuori.webp", "f_1.webp", "sotto/f_00002.00.webp", "PIL.py"]))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual([f.name for f in (self.lavoro / "fotogrammi").iterdir()], ["f_00000.00.webp"])
        self.assertFalse((self.base / "fuori.webp").exists())

    def test_mai_dentro_al_repository(self):
        dentro = STRUMENTO.parent.parent / "lavoro"
        r = esegui("apri", dentro, pacchetto(self.base / "1.zip", 1, 1, [0]))
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("pubblico", r.stderr)
        self.assertFalse(dentro.exists())


if __name__ == "__main__":
    unittest.main()
