#!/usr/bin/env python3
"""Copia di sicurezza dei dati del club: tutte le tabelle in un file solo, SEMPRE cifrato.

  tools/db/backup.py FILE

Legge con la Management API di Supabase (come migrate_api.py) tutte le tabelle di public e gli
account (auth.users e auth.identities, senza i quali nessuno rientrerebbe). Le foto, i vocali e
gli altri file dello Storage non ci sono. Le righe passano da qui a openssl senza toccare il
disco: il repository è pubblico, quindi il file lo può scaricare chiunque. Alla fine il file si
riapre e si ricontano le righe. Si stampano solo nomi di tabelle e numeri.
Per tornare a una copia: ripristina.py.

Variabili d'ambiente:
  SUPABASE_ACCESS_TOKEN   token personale (sbp_...)
  SUPABASE_PROJECT_REF    riferimento del progetto
  BACKUP_PASSWORD         password della copia, almeno 16 caratteri
"""
from __future__ import annotations

import gzip
import json
import os
import re
import subprocess
import sys
import time
import zlib
from contextlib import contextmanager
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from migrate_api import letterale, query  # noqa: E402

RIGHE_BLOCCO = 500
RIGHE_RICHIESTA = 2000
OPENSSL = ["openssl", "enc", "-aes-256-cbc", "-pbkdf2", "-iter", "600000", "-pass", "env:BACKUP_PASSWORD"]

# schema_migrations no: dice quali migrazioni ha il database di adesso, non quello della copia.
TABELLE = """
select format('%I.%I', n.nspname, c.relname) as nome,
  (select json_agg(a.attname order by a.attnum) from pg_attribute a
   where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = '') as colonne,
  (select string_agg(format('%I', a.attname), ', ' order by a.attnum)
   from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
   where i.indrelid = c.oid and i.indisprimary) as chiave,
  (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from %I.%I', n.nspname, c.relname),
                                       false, true, '')))[1]::text::int as righe
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where c.relkind in ('r', 'p') and not c.relispartition
  and ((n.nspname = 'public' and c.relname <> 'schema_migrations')
    or (n.nspname = 'auth' and c.relname in ('users', 'identities')))
order by 1
"""


def accesso() -> tuple[str, str]:
    """Riferimento e token del progetto; si ferma se manca qualcosa, password compresa."""
    if len(os.environ.get("BACKUP_PASSWORD", "")) < 16:
        sys.exit("::error::Manca il secret BACKUP_PASSWORD (almeno 16 caratteri): senza password i dati "
                 "del club finirebbero in chiaro in un repository pubblico. Come si crea: "
                 "docs/SETUP_SUPABASE.md, \"Copia dei dati\"")
    token = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
    ref = os.environ.get("SUPABASE_PROJECT_REF", "").strip()
    if not token.startswith("sbp_"):
        sys.exit("::error::SUPABASE_ACCESS_TOKEN deve iniziare con sbp_ (token personale)")
    if not re.fullmatch(r"[a-z0-9]{10,40}", ref):
        sys.exit("::error::SUPABASE_PROJECT_REF mancante o non valido")
    return ref, token


def chiedi(ref: str, token: str, sql: str, cosa: str) -> list:
    """query(), ma se va male dice solo dove: i log sono pubblici e nel messaggio di Postgres
    possono esserci le righe. Se le richieste sono troppe aspetta il minuto dopo."""
    for tentativo in range(5):
        try:
            return query(ref, token, sql)
        except SystemExit as e:
            errore = str(e)
            if not errore.startswith("Errore"):
                raise
            if not errore.startswith("Errore 429"):
                break
            time.sleep(60)
    codice = re.search(r"ERROR:\s+([0-9A-Z]{5})\b", errore) or re.match(r"Errore (\d+)", errore)
    sys.exit(f"::error::Il database ha dato errore ({codice[1]}): {cosa}")


@contextmanager
def scrivi_cifrato(file: str):
    p = subprocess.Popen([*OPENSSL, "-salt", "-out", file], stdin=subprocess.PIPE)
    with p.stdin, gzip.open(p.stdin, "wt", encoding="utf-8") as testo:
        yield testo
    if p.wait() != 0:
        sys.exit("::error::openssl non è riuscito a cifrare la copia")


def leggi(file: str):
    """I blocchi di righe di una copia, uno per volta. Si ferma se è rovinata o incompleta."""
    p = subprocess.Popen([*OPENSSL, "-d", "-in", file], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    fine = False
    try:
        with gzip.open(p.stdout, "rt", encoding="utf-8") as testo:
            for riga in testo:
                blocco = json.loads(riga)
                fine = blocco == "fine"
                if not fine:
                    yield blocco
    except (OSError, EOFError, ValueError, zlib.error):
        fine = False
    finally:
        p.stdout.close()
        p.wait()
    if not fine:
        sys.exit("::error::La copia non si apre: password sbagliata o file rovinato")


def conta(blocchi) -> dict[str, int]:
    righe: dict[str, int] = {}
    for b in blocchi:
        righe[b["tabella"]] = righe.get(b["tabella"], 0) + b["quante"]
    return righe


def richieste(tabelle: list):
    """Le letture da fare: le tabelle piccole insieme, quelle grandi a blocchi. Così le richieste
    sono poche (la Management API ne accetta un certo numero al minuto) e nessuna è troppo grossa."""
    letture, righe = [], 0
    for t in tabelle:
        blocchi = t["righe"] // RIGHE_BLOCCO + 1
        for i in range(blocchi):
            # Un blocco secondo la chiave: chi scrive intanto non fa saltare né ripetere righe.
            blocco = f"(hashtext(({t['chiave'] or 'riga_'})::text)::bigint + 2147483648) % {blocchi} = {i}"
            # Le righe restano il testo di Postgres: un numero riscritto da qui perderebbe cifre.
            lettura = (f"select {letterale(t['nome'])} as tabella, count(*) as quante, "
                       f"coalesce(json_agg(riga_), '[]')::text as righe from {t['nome']} riga_ where {blocco}")
            if letture and righe + t["righe"] // blocchi > RIGHE_RICHIESTA:
                yield " union all ".join(letture)
                letture, righe = [], 0
            letture.append(lettura)
            righe += t["righe"] // blocchi
    yield " union all ".join(letture)


def copia(ref: str, token: str, file: str) -> dict[str, int]:
    tabelle = chiedi(ref, token, TABELLE, "elenco delle tabelle")
    colonne = {t["nome"]: t["colonne"] for t in tabelle}
    righe: dict[str, int] = {}
    with scrivi_cifrato(file) as testo:
        for sql in richieste(tabelle):
            for b in chiedi(ref, token, sql, "lettura delle righe"):
                nome, quante = b["tabella"], int(b["quante"])
                righe[nome] = righe.get(nome, 0) + quante
                testo.write(json.dumps({"tabella": nome, "colonne": colonne[nome], "quante": quante,
                                        "righe": b["righe"]}, ensure_ascii=False) + "\n")
        testo.write('"fine"\n')
    return righe


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    file = sys.argv[1]
    ref, token = accesso()
    righe = copia(ref, token, file)
    # Una copia mai riaperta non vale.
    if conta(leggi(file)) != righe:
        sys.exit("::error::La copia riaperta non ha le stesse righe")
    for nome, n in righe.items():
        print(f"{nome:<34}{n:>8}")
    print(f"Copia cifrata e riaperta: {len(righe)} tabelle, {sum(righe.values())} righe, "
          f"{Path(file).stat().st_size / 1024:.0f} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
