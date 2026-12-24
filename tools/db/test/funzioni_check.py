#!/usr/bin/env python3
"""Controlla le letture delle funzioni del server che prendono una tabella dentro l'altra.

Quando due tabelle hanno più di un legame, il server di Supabase rifiuta la lettura se non si dice
quale: `profiles!messages_author_id_fkey(display_name)`. Senza, la notifica sparisce e nessuno se
ne accorge: è successo a quelle della chat quando la 0030 ha aggiunto i voti dei sondaggi. Qui il
nome del legame si pretende sempre, perché una migrazione nuova può aggiungerne un altro, e si
controlla che nel database (PGDATABASE, con tutte le migrazioni) esista davvero.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
READ = re.compile(r'\.from\("(\w+)"\)\s*\.select\(\s*"([^"]*)"')
EMBED = re.compile(r"(\w+)(?:!(\w+))?\(")

wrong, found = [], 0
for file in sorted((ROOT / "supabase" / "functions").rglob("*.ts")):
    if file.name.endswith("_test.ts"):
        continue
    source = file.read_text(encoding="utf-8")
    for read in READ.finditer(source):
        table, columns = read.groups()
        line = source.count("\n", 0, read.start()) + 1
        for other, link in EMBED.findall(columns):
            found += 1
            where = f"{file.relative_to(ROOT)}:{line}: {other} letto da {table}"
            if not link:
                wrong.append(f"{where} senza dire con quale legame ({other}!nome_del_vincolo)")
                continue
            exists = subprocess.run(
                ["psql", "-X", "-At", "-v", "ON_ERROR_STOP=1", "-c",
                 "select count(*) from pg_constraint where contype = 'f'"
                 f" and conname = '{link}' and conrelid = 'public.{table}'::regclass"
                 f" and confrelid = 'public.{other}'::regclass"],
                check=True, capture_output=True, text=True).stdout.strip()
            if exists != "1":
                wrong.append(f"{where}: il legame {link} non esiste")
if wrong:
    sys.exit("\n".join(wrong))
if not found:
    sys.exit("Nessuna lettura trovata nelle funzioni: il controllo non guarda più niente")
print(f"  letture delle funzioni: {found} legami controllati")
