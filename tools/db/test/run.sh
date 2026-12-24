#!/usr/bin/env bash
# Prova tutte le migrazioni su un database PostgreSQL vuoto, poi esegue i controlli di checks.sql
# e prova la copia di sicurezza.
# Uso: PGHOST=... PGUSER=... PGPASSWORD=... tools/db/test/run.sh
# (in CI usa il PostgreSQL già presente sul runner; in locale qualsiasi PostgreSQL 15+).
set -euo pipefail
export PGOPTIONS="-c client_min_messages=error"
cd "$(dirname "$0")/../../.."

DB="milanac_test_$$"
psql -v ON_ERROR_STOP=1 -q -d postgres -c "create database $DB"
trap 'psql -q -d postgres -c "drop database if exists $DB with (force)" >/dev/null' EXIT

run() { psql -v ON_ERROR_STOP=1 -q -X -d "$DB" "$@"; }

# Supabase rifiuta DELETE e UPDATE senza WHERE dalle chiamate dell'app (safeupdate).
python3 tools/db/test/safeupdate_check.py supabase/migrations/*.sql

run -f tools/db/test/supabase_stubs.sql
for f in supabase/migrations/*.sql; do
  echo "→ $(basename "$f")"
  # Dal 30 ottobre 2026 Supabase non dà più da sé i permessi sulle tabelle nuove: una migrazione
  # che dimentica i GRANT deve fallire qui, non sul database vero.
  case "$(basename "$f")" in 0045_*)
    run -c "alter default privileges in schema public revoke all on tables from anon, authenticated, service_role" ;;
  esac
  # pg_net e pg_cron non esistono su un PostgreSQL normale: li sostituiscono gli stub.
  sed -E -e 's/^create extension if not exists pg_net.*$/-- (pg_net: stub di test)/' \
         -e 's/^create extension if not exists pg_cron.*$/-- (pg_cron: stub di test)/' "$f" \
    | run -1 -f -
done
echo "→ controlli"
PGDATABASE="$DB" python3 tools/db/test/funzioni_check.py
run -f tools/db/test/checks.sql >/dev/null
# I controlli hanno lasciato dati in quasi tutte le tabelle: con quelli si prova la copia di sicurezza.
echo "→ copia e ripristino"
PGDATABASE="$DB" python3 tools/db/test/copia_test.py
echo "Migrazioni e controlli OK"
