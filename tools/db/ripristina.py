#!/usr/bin/env python3
"""Riporta il database a una copia fatta da backup.py. Quello che è cambiato dopo si perde.

  CONFERMA=RIPRISTINA tools/db/ripristina.py FILE

Il database deve avere già le migrazioni (anche più nuove della copia: le colonne che la copia non
conosce prendono il valore di serie). Le righe si caricano prima in una tabella d'appoggio, poi si
sostituiscono tutte insieme: se qualcosa va storto resta tutto com'era. Si stampano solo nomi di
tabelle e numeri. Servono le stesse variabili d'ambiente di backup.py.

Le chiavi con cui il database chiama le funzioni e la versione minima dell'app restano quelle di
adesso: cambiano a ogni pubblicazione, con quelle della copia le notifiche si fermerebbero.
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from backup import TABELLE, accesso, chiedi, conta, leggi  # noqa: E402
from migrate_api import letterale, query  # noqa: E402

APPOGGIO = """
drop schema if exists ripristino cascade;
create schema ripristino;
create table ripristino.blocchi (tabella text, colonne json, righe json);
"""

# Con "replica" non partono né trigger né chiavi esterne: niente notifiche, e l'ordine non conta.
SOSTITUISCI = """
begin;
set local session_replication_role = replica;
create temporary table tecniche on commit drop as
  select * from public.app_config where key ~ '^(notify_|vapid_|min_build_)';
-- I vincoli "not valid" non valgono per le righe più vecchie di loro, che nella copia ci sono: si
-- tolgono per il tempo del ripristino e si rimettono uguali.
create temporary table vincoli on commit drop as
  select conrelid::regclass::text as tabella, conname, pg_get_constraintdef(oid) as regola
  from pg_constraint where contype = 'c' and not convalidated and connamespace = 'public'::regnamespace;
do $$
declare
  t record;
  c record;
  nomi text;
  n bigint;
  tolte bigint;
begin
  for c in select * from vincoli loop
    execute format('alter table %s drop constraint %I', c.tabella, c.conname);
  end loop;
  for t in select distinct on (tabella) tabella, colonne from ripristino.blocchi
           where to_regclass(tabella) is not null loop
    select string_agg(format('%I', attname), ', ' order by attnum) into nomi from pg_attribute
    where attrelid = t.tabella::regclass and attnum > 0 and not attisdropped and attgenerated = ''
      and attname in (select json_array_elements_text(t.colonne));
    execute format('delete from %s where true', t.tabella);
    execute format('insert into %1$s (%2$s) overriding system value select %2$s from (select r.* from '
                   'ripristino.blocchi b, json_populate_recordset(null::%1$s, b.righe) r where b.tabella = %3$L) x',
                   t.tabella, nomi, t.tabella);
    -- I numeri automatici ripartono dopo l'ultimo usato.
    for c in select attname, pg_get_serial_sequence(t.tabella, attname) as sequenza from pg_attribute
             where attrelid = t.tabella::regclass and attnum > 0 and not attisdropped
               and pg_get_serial_sequence(t.tabella, attname) is not null loop
      execute format('select setval(%L, coalesce(max(%I), 0) + 1, false) from %s', c.sequenza, c.attname, t.tabella);
    end loop;
  end loop;
  -- Righe che puntano a qualcosa che nella copia non c'è: le sessioni di chi si è iscritto dopo, o
  -- quello che è stato scritto mentre la copia si faceva. Come se l'altra riga fosse stata
  -- eliminata; di un file dello Storage si svuota solo il proprietario. Le tabelle di Supabase su
  -- cui non si ha il permesso restano come sono.
  loop
    tolte := 0;
    for c in
      select figlia, madre, svuotare,
             string_agg(format('f.%I = m.%I', a.attname, b.attname), ' and ') as uguali,
             string_agg(format('f.%I is not null', a.attname), ' and ') as piene,
             string_agg(format('%I = null', a.attname), ', ') as svuota
      from (select oid, conrelid::regclass as figlia, confrelid::regclass as madre, conkey, confkey,
                   confdeltype = 'n' or connamespace = to_regnamespace('storage') as svuotare
            from pg_constraint
            where contype = 'f' and confrelid in (select oid from pg_class where relnamespace in (
                                                    to_regnamespace('public'), to_regnamespace('auth')))) k
      cross join lateral unnest(conkey, confkey) u(da, a)
      join pg_attribute a on a.attrelid = figlia and a.attnum = u.da
      join pg_attribute b on b.attrelid = madre and b.attnum = u.a
      where has_table_privilege(figlia, 'select') and has_table_privilege(madre, 'select')
        and has_table_privilege(figlia, case when svuotare then 'update' else 'delete' end)
      group by k.oid, figlia, madre, svuotare
    loop
      execute format(case when c.svuotare then 'update %1$s f set %4$s' else 'delete from %1$s f' end
                     || ' where %3$s and not exists (select 1 from %2$s m where %5$s)',
                     c.figlia, c.madre, c.piene, c.svuota, c.uguali);
      get diagnostics n = row_count;
      tolte := tolte + n;
    end loop;
    exit when tolte = 0;
  end loop;
  for c in select * from vincoli loop
    execute format('alter table %s add constraint %I %s', c.tabella, c.conname, c.regola);
  end loop;
end $$;
insert into public.app_config select * from tecniche on conflict (key) do update set value = excluded.value;
commit;
"""


def gruppi(blocchi):
    """I blocchi da inserire, in richieste di circa mezzo mega."""
    valori, peso = [], 0
    for b in blocchi:
        colonne = json.dumps(b["colonne"], ensure_ascii=False)
        valori.append(f"({letterale(b['tabella'])}, {letterale(colonne)}, {letterale(b['righe'])})")
        peso += len(b["righe"])
        if peso > 500_000:
            yield ", ".join(valori)
            valori, peso = [], 0
    if valori:
        yield ", ".join(valori)


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    file = sys.argv[1]
    ref, token = accesso()
    if os.environ.get("CONFERMA") != "RIPRISTINA":
        sys.exit("::error::Per sostituire i dati di adesso con quelli della copia serve CONFERMA=RIPRISTINA")
    # Prima si legge tutta, così una copia rovinata non arriva nemmeno al database.
    attese = conta(leggi(file))

    try:
        chiedi(ref, token, APPOGGIO, "tabella d'appoggio")
        for valori in gruppi(leggi(file)):
            chiedi(ref, token, f"insert into ripristino.blocchi values {valori}", "caricamento della copia")
        chiedi(ref, token, SOSTITUISCI, "sostituzione dei dati, è rimasto tutto com'era")
    finally:
        query(ref, token, "drop schema if exists ripristino cascade")

    adesso = {t["nome"]: t["righe"] for t in chiedi(ref, token, TABELLE, "conteggio finale")}
    print(f"{'tabella':<34}{'copia':>8}{'adesso':>8}")
    for nome, n in attese.items():
        ora = adesso.get(nome, "tolta")
        print(f"{nome:<34}{n:>8}{ora:>8}{'' if ora == n else '  ←'}")
    print("Ripristino fatto.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
