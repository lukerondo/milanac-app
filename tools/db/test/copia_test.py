#!/usr/bin/env python3
"""Prova backup.py e ripristina.py sul database pieno dei controlli (lo lancia run.sh): copia,
svuota, ripristina, confronta. Al posto della Management API c'è psql su PGDATABASE.
"""
from __future__ import annotations

import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import backup  # noqa: E402
import ripristina  # noqa: E402

os.environ |= {"SUPABASE_ACCESS_TOKEN": "sbp_prova", "SUPABASE_PROJECT_REF": "provalocale0000",
               "BACKUP_PASSWORD": "password-di-prova"}


def sql(comando: str) -> str:
    return subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1"], input=comando, text=True,
                          stdout=subprocess.PIPE, check=True).stdout.strip()


def query_locale(_ref: str, _token: str, comando: str) -> list:
    """Come migrate_api.query: righe in JSON, e per un errore SystemExit con il testo di Postgres."""
    leggere = comando.strip().lower().startswith("select")
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose"], text=True,
                       input=f"select coalesce(json_agg(q), '[]') from ({comando}) q" if leggere else comando,
                       capture_output=True)
    if r.returncode != 0:
        raise SystemExit(f"Errore 400 da Supabase: {json.dumps({'message': r.stderr})}")
    return json.loads(r.stdout) if leggere else []


backup.query = ripristina.query = query_locale


def lancia(modulo, file: str, **ambiente: str) -> tuple[bool, str]:
    """Il comando come da terminale: se è riuscito, e tutto quello che ha stampato."""
    prima, sys.argv, uscita = dict(os.environ), [modulo.__name__, file], io.StringIO()
    os.environ.update(ambiente)
    try:
        with contextlib.redirect_stdout(uscita):
            return modulo.main() == 0, uscita.getvalue()
    except SystemExit as e:
        return False, uscita.getvalue() + str(e)
    finally:
        os.environ.clear()
        os.environ.update(prima)


def impronte() -> dict[str, str]:
    """Quante righe e quali, tabella per tabella (senza la colonna aggiunta dopo la copia)."""
    return {t["nome"]: sql(f"select count(*), md5(coalesce(string_agg(r, '' order by r), '')) from "
                           f"(select (to_jsonb(riga_) - 'nuova')::text as r from {t['nome']} riga_) x")
            for t in query_locale("", "", backup.TABELLE)}


# Quello che Supabase ha in più: identità (con una colonna calcolata) e sessioni. E una riga con
# tutto ciò che potrebbe rompersi passando da un file: a capo, virgolette, dollari, emoji, decimali.
sql("""
create table auth.identities (id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade, identity_data jsonb not null,
  email text generated always as (lower(identity_data->>'email')) stored);
create table auth.sessions (id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade);
create table auth.refresh_tokens (id bigserial primary key, session_id uuid references auth.sessions on delete cascade);
insert into auth.identities (user_id, identity_data) select id, jsonb_build_object('email', email) from auth.users;
insert into auth.sessions (user_id) select id from auth.users;
-- In qualche versione il proprietario di un file è legato all'account.
alter table storage.objects add constraint objects_owner_fkey foreign key (owner) references auth.users;
create table public.tolta_dopo (id int primary key, x double precision, n numeric, d bytea, a text[], t text);
insert into public.tolta_dopo values (1, 0.1, 1, null, null, null);
create table public.difficile (id int generated always as identity primary key, x double precision, n numeric,
  d bytea, a text[], t text, j jsonb, quando timestamptz);
-- Scritte mentre la copia si faceva: puntano a un account che nella copia non c'è.
create table public.appesa (id int primary key, autore uuid references auth.users on delete set null,
  membro uuid references auth.users on delete cascade);
set session_replication_role = replica;
insert into public.appesa values (1, gen_random_uuid(), null), (2, null, gen_random_uuid()),
  (3, (select min(id::text)::uuid from auth.users), null);
set session_replication_role = origin;
-- Una riga più vecchia di un vincolo: c'è, anche se adesso non si potrebbe più scrivere.
create table public.vecchia (id int primary key, t text);
insert into public.vecchia values (1, repeat('x', 50));
alter table public.vecchia add constraint vecchia_corta check (char_length(t) <= 40) not valid;
insert into public.app_config values ('notify_secret', 'quello della copia'), ('vapid_public_key', 'della copia')
  on conflict (key) do update set value = excluded.value;
insert into public.difficile (x, n, d, a, t, j, quando)
  select 0.1 + 0.2, 12345678901234567890.123456789, '\\x00ff', array['a,b', '"c"', null, ''],
         E'$v1$ "ciao"\\n\\\\ l''ora 😀 ' || n, '{"n": 1.50, "z": null}', now() from generate_series(1, 1203) n;
""")
prima = impronte()
assert len(prima) > 40 and sum(int(i.split("|")[0]) for i in prima.values()) > 1500, "il database di prova è pieno"

with tempfile.TemporaryDirectory() as cartella:
    file = f"{cartella}/copia.cifrata"

    # Senza password non si copia niente.
    for password in ("", "troppo-corta"):
        ok, detto = lancia(backup, file, BACKUP_PASSWORD=password)
        assert not ok and "Manca il secret BACKUP_PASSWORD" in detto and not Path(file).exists(), detto

    # La prima richiesta trova il limite della Management API: si aspetta un minuto e si riprova.
    attese = []
    backup.time.sleep = attese.append

    def troppe(*_):
        backup.query = query_locale
        raise SystemExit('Errore 429 da Supabase: {"message": "Too many requests"}')

    backup.query = troppe
    ok, detto = lancia(backup, file)
    assert ok and attese == [60], detto
    nomi = [r["v"] for r in query_locale("", "", "select email as v from auth.users where email is not null "
                                                 "union select display_name from profiles where display_name ~ '....'")]
    assert nomi and not [n for n in nomi if n in detto], "nei log solo nomi di tabelle e numeri"
    contenuto = Path(file).read_bytes()
    assert contenuto.startswith(b"Salted__") and b"example.com" not in contenuto, "il file è cifrato"

    # Dopo la copia: tutto cancellato, uno si iscrive, una tabella in meno e una colonna in più.
    sql("set session_replication_role = replica;" + "".join(f"delete from {t} where true;" for t in prima) + """
        delete from auth.sessions where user_id in (select user_id from auth.sessions limit 1);
        insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000c0d1', 'dopo@example.com');
        insert into public.profiles (id, display_name) values ('00000000-0000-0000-0000-00000000c0d1', 'DOPO');
        insert into auth.sessions (user_id) values ('00000000-0000-0000-0000-00000000c0d1');
        insert into auth.refresh_tokens (session_id) select id from auth.sessions;
        insert into storage.objects (bucket_id, name, owner)
          values ('chat', 'dopo.jpg', '00000000-0000-0000-0000-00000000c0d1');
        insert into public.app_config values ('notify_secret', 'quello di oggi'), ('min_build_android', '263590000');
        drop table public.tolta_dopo;
        alter table public.channels add column nuova int not null default 7;""")
    del prima["public.tolta_dopo"]
    vuoto = impronte()

    # Quello che si ferma non tocca niente.
    for motivo, ambiente in (("CONFERMA=RIPRISTINA", {}),
                             ("password sbagliata", {"CONFERMA": "RIPRISTINA", "BACKUP_PASSWORD": "un'altra password lunga"})):
        ok, detto = lancia(ripristina, file, **ambiente)
        assert not ok and motivo in detto and impronte() == vuoto, detto
    meta = len(contenuto) // 2
    for rovinata in (contenuto[:meta], contenuto[:meta] + bytes([contenuto[meta] ^ 1]) + contenuto[meta + 1:]):
        Path(f"{cartella}/rovinata").write_bytes(rovinata)
        ok, detto = lancia(ripristina, f"{cartella}/rovinata", CONFERMA="RIPRISTINA")
        assert not ok and "file rovinato" in detto and impronte() == vuoto, detto

    # Un errore del database a metà: tutto resta com'era, e nel log pubblico niente righe.
    sql("alter table profiles add constraint niente_pirlo check (display_name <> 'PIRLO')")
    ok, detto = lancia(ripristina, file, CONFERMA="RIPRISTINA")
    assert not ok and "(23514)" in detto and "PIRLO" not in detto and impronte() == vuoto, detto
    assert sql("select to_regnamespace('ripristino') is null") == "t", "niente dati lasciati in giro"
    sql("alter table profiles drop constraint niente_pirlo")

    ok, detto = lancia(ripristina, file, CONFERMA="RIPRISTINA")
    assert ok, detto
    assert not [n for n in nomi if n in detto], "nei log solo nomi di tabelle e numeri"

assert sql("select string_agg(key || '=' || value, ', ' order by key) from app_config "
           "where key ~ '^(notify_secret|vapid_|min_build_android)'") == (
    "min_build_android=263590000, notify_secret=quello di oggi, vapid_public_key=della copia"
), "le chiavi di adesso restano, quelle che mancano tornano dalla copia"
sql("update app_config set value = 'quello della copia' where key = 'notify_secret';"
    "delete from app_config where key = 'min_build_android'")
assert sql("select convalidated from pg_constraint where conname = 'vecchia_corta'") == "f", "il vincolo è tornato com'era"

del prima["public.appesa"]
dopo = impronte()
del dopo["public.appesa"]
assert dopo == prima, f"diverse dopo il ripristino: {[t for t in prima if dopo.get(t) != prima[t]]}"
assert sql("select bool_and(nuova = 7) from channels") == "t", "la colonna nuova ha il valore di serie"
assert sql("""select count(*) from auth.sessions s where not exists
              (select 1 from auth.users u where u.id = s.user_id)""") == "0", "via la sessione di chi si è iscritto dopo"
quante = str(int(prima["auth.users"].split("|")[0]) - 1)
assert sql("select count(*) from auth.sessions") == quante, "le altre restano"
assert sql("select count(*) from auth.refresh_tokens") == quante, "e così i loro codici"
assert sql("select owner is null from storage.objects where name = 'dopo.jpg'") == "t", "del file va via il proprietario"
assert sql("select string_agg(id || case when autore is null then '' else ' con autore' end, ', ' order by id) "
           "from appesa") == "1, 3 con autore", "chi non c'è più: via l'autore, o via la riga"
assert sql("insert into difficile (t) values ('dopo') returning id") == "1204", "i numeri automatici ripartono dall'ultimo"
assert sql("select to_regnamespace('ripristino') is null") == "t", "niente tabella d'appoggio"
print(f"Copia, svuotamento e ripristino OK ({len(prima)} tabelle)")
