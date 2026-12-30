-- Controlli della migrazione 0055: segni di vita fuori dal tempo reale, motivi di uscita,
-- regola del silenzio e di chi resta solo nella stanza.
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);

begin;
insert into app_config (key, value) values
  ('signup_mode', 'aperte'), ('notify_url', 'https://example.invalid/notify'), ('notify_secret', 'prova')
on conflict (key) do update set value = excluded.value;
delete from app_config where key = 'signup_approval';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000055d1', 'capo55@example.com'),
  ('00000000-0000-0000-0000-0000000055a1', 'uno55@example.com'),
  ('00000000-0000-0000-0000-0000000055a2', 'due55@example.com');
update profiles set club_role = 'direttivo', display_name = 'CAPO55' where id = '00000000-0000-0000-0000-0000000055d1';
update profiles set club_role = 'giocatore', display_name = 'UNO55' where id = '00000000-0000-0000-0000-0000000055a1';
update profiles set club_role = 'giocatore', display_name = 'DUE55' where id = '00000000-0000-0000-0000-0000000055a2';
-- Si parte senza stanze: i controlli precedenti hanno lasciato sessioni (anche finte, per
-- provare il tetto dei minuti).
delete from voice_sessions where true;
delete from voice_rooms where true;
select set_config('test.t0', now()::text, false);

-- "Adesso" è t0 più [dopo].
create function pg_temp.dopo(dopo interval) returns void language plpgsql as $$
begin
  perform set_config('milanac.now', (current_setting('test.t0')::timestamptz + dopo)::text, false);
end $$;
-- Il segno di vita dell'app nuova per la sessione salvata in [chiave].
create function pg_temp.battito(chiave text, parla boolean default false, conferma boolean default false)
returns jsonb language sql as $$
  select voice_beat(current_setting(chiave)::uuid, false, parla, conferma)
$$;
create function pg_temp.sessione(chiave text) returns voice_sessions language sql as $$
  select s from voice_sessions s where s.id = current_setting(chiave)::uuid
$$;

do $$ begin
  assert (select value from app_config where key = 'voice_idle_minutes') = '20', '20 minuti di silenzio di serie';
  assert (select value from app_config where key = 'voice_alone_minutes') = '10', '10 minuti da soli di serie';
  assert (select value from app_config where key = 'voice_warn_seconds') = '120', 'avviso due minuti prima';
  assert not has_table_privilege('authenticated', 'public.voice_presence', 'select'),
    'i segni di vita non si leggono dall''app';
  assert not has_table_privilege('anon', 'public.voice_presence', 'select'), 'né da fuori';
  assert not has_function_privilege('anon', 'public.voice_beat(uuid, boolean, boolean, boolean)', 'execute'),
    'il segno di vita nuovo non si chiama senza accesso';
  assert not has_function_privilege('authenticated', 'public.voice_end(uuid, text, timestamptz)', 'execute'),
    'la chiusura di una sessione è solo del server';
  assert not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and tablename = 'voice_presence'),
    'i segni di vita restano fuori dal tempo reale';
end $$;

-- ================================================================ due persone, app nuova
select pg_temp.dopo('0');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select set_config('test.stanza55', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.s1', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
do $$
declare b jsonb := pg_temp.battito('test.s1');
begin
  assert b->>'state' = 'ok', 'dentro';
  assert (b->>'idle_in')::int = 1200, 'venti minuti di silenzio davanti';
  assert (b->>'alone_in')::int = 600, 'da solo: dieci minuti';
  assert (b->>'warn')::int = 120, 'avviso a due minuti';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
select set_config('test.s2', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
do $$
declare b jsonb := pg_temp.battito('test.s2');
begin
  assert b->>'state' = 'ok' and b->'alone_in' = 'null'::jsonb, 'in due: nessun conto da soli';
end $$;

-- Il segno di vita non tocca la riga della sessione (niente giro in tempo reale a ogni battito).
reset role;
select set_config('test.hb', (pg_temp.sessione('test.s1')).heartbeat_at::text, false);
select pg_temp.dopo('20 seconds');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select pg_temp.battito('test.s1');
reset role;
do $$ begin
  assert (pg_temp.sessione('test.s1')).heartbeat_at = current_setting('test.hb')::timestamptz,
    'la riga della sessione resta com''era';
  assert (select beat_at from voice_presence where session_id = current_setting('test.s1')::uuid)
    = app_now(), 'il segno di vita è nella sua tabella';
  assert (select ttl_seconds from voice_presence where session_id = current_setting('test.s1')::uuid) = 75,
    'app nuova: 75 secondi di tolleranza';
end $$;

-- A 18 minuti e mezzo dal'ultima parola l'avviso è vicino; "Sono qui" azzera il conto, e
-- anche parlare.
select pg_temp.dopo('18 minutes 30 seconds');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
do $$
declare b jsonb := pg_temp.battito('test.s1');
begin
  assert b->>'state' = 'ok' and (b->>'idle_in')::int = 90, 'manca un minuto e mezzo: ' || b::text;
  b := pg_temp.battito('test.s1', conferma => true);
  assert (b->>'idle_in')::int = 1200, '"Sono qui" azzera il conto';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
do $$
declare b jsonb := pg_temp.battito('test.s2', parla => true);
begin
  assert (b->>'idle_in')::int = 1200, 'chi parla resta';
end $$;

-- A 39 minuti: il secondo ha parlato l'ultima volta a 18 e mezzo, quindi esce per silenzio; il
-- primo ha confermato a 18 e mezzo e nel frattempo ha continuato a dare segni di vita.
select pg_temp.dopo('30 minutes');
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select pg_temp.battito('test.s1', parla => true);
select pg_temp.dopo('39 minutes');
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
do $$
declare b jsonb := pg_temp.battito('test.s2');
begin
  assert b->>'state' = 'idle', 'venti minuti senza parlare: fuori (' || b::text || ')';
  assert (b->>'idle_minutes')::int = 20, 'il messaggio sa di quanti minuti si parla';
  assert pg_temp.battito('test.s2')->>'state' = 'idle', 'lo ripete a chi lo chiede di nuovo';
end $$;
reset role;
do $$ begin
  assert (pg_temp.sessione('test.s2')).left_reason = 'idle', 'motivo: silenzio';
  assert (pg_temp.sessione('test.s2')).left_at = app_now(), 'uscito adesso: i minuti contano fin qui';
  assert (select closed_at is null from voice_rooms where id = current_setting('test.stanza55')::uuid),
    'la stanza resta aperta per chi c''è';
end $$;

-- Il primo resta solo: dieci minuti dall'uscita dell'altro, salvo "Sono qui".
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
do $$
declare b jsonb := pg_temp.battito('test.s1', parla => true);
begin
  assert (b->>'alone_in')::int = 600, 'solo da adesso: ' || b::text;
end $$;
select pg_temp.dopo('48 minutes');
do $$
declare b jsonb := pg_temp.battito('test.s1', parla => true);
begin
  assert (b->>'alone_in')::int = 60, 'parlare da soli non allunga il conto: ' || b::text;
  b := pg_temp.battito('test.s1', conferma => true);
  assert (b->>'alone_in')::int = 600, '"Sono qui" sì';
end $$;
select pg_temp.dopo('58 minutes 20 seconds');
do $$
declare b jsonb := pg_temp.battito('test.s1', parla => true);
begin
  assert b->>'state' = 'alone', 'dieci minuti da solo: fuori (' || b::text || ')';
end $$;
reset role;
do $$ begin
  assert (pg_temp.sessione('test.s1')).left_reason = 'alone', 'motivo: rimasto solo';
  assert (select closed_at is not null from voice_rooms where id = current_setting('test.stanza55')::uuid),
    'uscito l''ultimo, la stanza si chiude';
end $$;

-- ================================================================ segnale perso e rientro
select pg_temp.dopo('60 minutes');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select set_config('test.stanza55', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.s1', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
select pg_temp.battito('test.s1', parla => true);
-- 70 secondi dopo il controllo non lo tocca; a 80 sì, con l'ora dell'ultimo segno di vita.
reset role;
select pg_temp.dopo('61 minutes 10 seconds');
select voice_tick();
do $$ begin
  assert (pg_temp.sessione('test.s1')).left_at is null, '70 secondi: ancora dentro';
end $$;
select pg_temp.dopo('61 minutes 20 seconds');
select voice_tick();
do $$ begin
  assert (pg_temp.sessione('test.s1')).left_reason = 'lost', 'motivo: segnale perso';
  assert (pg_temp.sessione('test.s1')).left_at = current_setting('test.t0')::timestamptz + interval '60 minutes',
    'uscito all''ultimo segno di vita';
  assert not exists (select 1 from voice_presence where session_id = current_setting('test.s1')::uuid),
    'il segno di vita di una sessione finita si butta';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
do $$ begin
  assert pg_temp.battito('test.s1')->>'state' = 'lost', 'l''app lo viene a sapere e può rientrare';
  assert voice_beat('00000000-0000-0000-0000-0000000055ff')->>'state' = 'gone', 'sessione inesistente';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
do $$ begin
  assert pg_temp.battito('test.s1')->>'state' = 'gone', 'la sessione di un altro non si tocca';
end $$;

-- ================================================================ app vecchia
-- Solo il segno di vita di prima: tre minuti di tolleranza e nessuna regola del silenzio.
select set_config('test.stanza55', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.s2', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
do $$ begin
  assert voice_heartbeat(current_setting('test.s2')::uuid, true), 'ancora dentro';
end $$;
reset role;
do $$ begin
  assert (pg_temp.sessione('test.s2')).muted, 'il microfono spento si vede';
  assert (select active_at is null and ttl_seconds = 180 from voice_presence
          where session_id = current_setting('test.s2')::uuid), 'app vecchia: tre minuti, nessun conto del silenzio';
end $$;
select pg_temp.dopo('63 minutes 50 seconds');
select voice_tick();
do $$ begin
  assert (pg_temp.sessione('test.s2')).left_at is null, 'due minuti e mezzo senza segnale: ancora dentro';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
select voice_heartbeat(current_setting('test.s2')::uuid, true);
reset role;
select pg_temp.dopo('65 minutes');
select voice_tick();
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a2');
select voice_heartbeat(current_setting('test.s2')::uuid, true);
reset role;
-- Mezz'ora da sola e in silenzio, ma con i suoi segni di vita: resta.
do $$
declare m int;
begin
  for m in 66..100 loop
    perform pg_temp.dopo(make_interval(mins => m));
    perform voice_heartbeat(current_setting('test.s2')::uuid, true);
    perform voice_tick();
  end loop;
  assert (pg_temp.sessione('test.s2')).left_at is null, 'l''app vecchia non viene fatta uscire per il silenzio';
end $$;
-- Senza segni di vita esce dopo tre minuti.
select pg_temp.dopo('104 minutes');
select voice_tick();
do $$ begin
  assert (pg_temp.sessione('test.s2')).left_reason = 'lost', 'app vecchia sparita: fuori dopo tre minuti';
end $$;

-- ================================================================ chiusura e regole spente
select pg_temp.dopo('110 minutes');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select set_config('test.stanza55', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.s1', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
select pg_temp.battito('test.s1');
select pg_temp.as_user('00000000-0000-0000-0000-0000000055d1');
select close_voice_room(current_setting('test.stanza55')::uuid);
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
do $$ begin
  assert pg_temp.battito('test.s1')->>'state' = 'closed', 'chiusa dal Direttivo: l''app lo dice';
end $$;

reset role;
update app_config set value = '0' where key in ('voice_idle_minutes', 'voice_alone_minutes');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
select set_config('test.stanza55', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.s1', join_voice_room(current_setting('test.stanza55')::uuid)::text, false);
select pg_temp.battito('test.s1');
select pg_temp.dopo('200 minutes');
do $$
declare b jsonb := pg_temp.battito('test.s1');
begin
  assert b->>'state' = 'ok' and b->'idle_in' = 'null'::jsonb and b->'alone_in' = 'null'::jsonb,
    'con 0 le due regole sono spente: ' || b::text;
end $$;
reset role;
select voice_tick();
do $$ begin
  assert (pg_temp.sessione('test.s1')).left_at is null, 'e il controllo di ogni minuto non fa uscire nessuno';
end $$;
update app_config set value = 'tanto' where key = 'voice_idle_minutes';
do $$ begin
  assert voice_limit('voice_idle_minutes', 20, 1440) = 20, 'un valore che non è un numero vale come quello di serie';
end $$;

-- Chi non vede più il canale esce al primo segno di vita.
select pg_temp.as_user(null);
update profiles set active = false where id = '00000000-0000-0000-0000-0000000055a1';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000055a1');
do $$ begin
  assert pg_temp.battito('test.s1')->>'state' = 'removed', 'sospeso: fuori dalla stanza';
end $$;
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);
rollback;
