-- Controlli della migrazione 0053: cancellazioni, pulizie della notte e attacchi di chi non è
-- (o non è più) un membro del club.
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);

-- Quante volte un testo compare ancora nei messaggi.
create function pg_temp.scritto(p_testo text) returns int language sql as $$
  select count(*)::int from messages where body ilike '%' || p_testo || '%'
$$;

-- ================================================================ cancellare l'account
begin;
insert into app_config (key, value) values
  ('signup_mode', 'aperte'), ('notify_url', 'https://example.invalid/notify'), ('notify_secret', 'prova')
on conflict (key) do update set value = excluded.value;
delete from app_config where key = 'signup_approval';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000053d1', 'capo53@example.com'),
  ('00000000-0000-0000-0000-0000000053d2', 'vice53@example.com'),
  ('00000000-0000-0000-0000-0000000053a1', 'addio53@example.com'),
  ('00000000-0000-0000-0000-0000000053a2', 'resta53@example.com');
insert into profile_private (id, first_name, last_name) values
  ('00000000-0000-0000-0000-0000000053a1', 'Addino', 'Partente'),
  ('00000000-0000-0000-0000-0000000053a2', 'Resto', 'Fedele');
update profiles set club_role = 'direttivo', display_name = 'CAPO53' where id = '00000000-0000-0000-0000-0000000053d1';
update profiles set club_role = 'direttivo', display_name = 'VICE53' where id = '00000000-0000-0000-0000-0000000053d2';
update profiles set club_role = 'giocatore', display_name = 'ADDIO53' where id = '00000000-0000-0000-0000-0000000053a1';
update profiles set club_role = 'giocatore', display_name = 'RESTA53' where id = '00000000-0000-0000-0000-0000000053a2';
do $$ begin
  assert pg_temp.scritto('Addino Partente') = 1, 'l''ingresso lascia nome e cognome nella Sala Direttivo';
end $$;

-- Chi se ne va ha scritto, risposto, reagito e caricato file; gli altri gli hanno risposto.
insert into storage.objects (bucket_id, name) values
  ('avatars', '00000000-0000-0000-0000-0000000053a1/foto_1.jpg'),
  ('avatars', '00000000-0000-0000-0000-0000000053a2/foto_1.jpg'),
  ('chat', '00000000-0000-0000-0000-0000000053a1/1.jpg'),
  ('chat', '00000000-0000-0000-0000-0000000053a1/2.m4a'),
  ('chat', '00000000-0000-0000-0000-0000000053a1/mai_partito.jpg'),
  ('chat', '00000000-0000-0000-0000-0000000053a2/3.jpg');
insert into cutout_failures (avatar_path) values ('00000000-0000-0000-0000-0000000053a1/foto_1.jpg');
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053a1');
insert into messages (id, channel_id, body, image_path)
  select '00000000-0000-0000-0000-0000005300a1', id, 'Foto di ADDIO', '00000000-0000-0000-0000-0000000053a1/1.jpg'
  from channels where slug = 'main';
insert into messages (channel_id, audio_path, duration_s)
  select id, '00000000-0000-0000-0000-0000000053a1/2.m4a', 5 from channels where slug = 'main';
insert into messages (channel_id, body, meta)
  select id, 'Chi viene?', '{"type": "poll", "options": ["Io", "No"], "multiple": false}'
  from channels where slug = 'main';
select register_device_token('telefono-addio', 'android');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053a2');
insert into messages (id, channel_id, body, reply_to, image_path)
  select '00000000-0000-0000-0000-0000005300a2', id, 'Bella!', '00000000-0000-0000-0000-0000005300a1',
         '00000000-0000-0000-0000-0000000053a2/3.jpg'
  from channels where slug = 'main';
select react_message('00000000-0000-0000-0000-0000005300a2', '🔥');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053a1');
select react_message('00000000-0000-0000-0000-0000005300a2', '👍');
reset role;
delete from net.calls where true;
set local role authenticated;
select delete_my_account();
reset role;
select pg_temp.as_user(null);
do $$
declare via uuid := '00000000-0000-0000-0000-0000000053a1';
begin
  assert not exists (select 1 from auth.users where id = via)
     and not exists (select 1 from profiles where id = via)
     and not exists (select 1 from profile_private where id = via)
     and not exists (select 1 from device_tokens where user_id = via), 'account, profilo, dati e telefoni via';
  assert not exists (select 1 from messages where author_id = via or meta->>'member' = via::text)
     and pg_temp.scritto('Foto di ADDIO') = 0 and pg_temp.scritto('Chi viene?') = 0,
    'via i suoi messaggi, sondaggi compresi';
  assert pg_temp.scritto('Addino') = 0 and pg_temp.scritto('Partente') = 0,
    'nome e cognome non restano nella Sala Direttivo';
  assert (select count(*) from storage_cleanup where path like via::text || '/%') = 4,
    'in coda foto del profilo, foto, vocale e l''allegato rimasto senza messaggio';
  assert not exists (select 1 from storage_cleanup where path like '00000000-0000-0000-0000-0000000053a2/%'),
    'i file degli altri non si toccano';
  assert (select count(*) from net.calls where body->>'kind' = 'cleanup') = 1, 'i file si tolgono subito';
  assert not exists (select 1 from cutout_failures where avatar_path like via::text || '/%'), 'niente resti del ritaglio';
  -- Agli altri restano le loro cose: la risposta senza la citazione e la propria reazione.
  assert (select reply_to is null and body = 'Bella!' from messages where id = '00000000-0000-0000-0000-0000005300a2'),
    'la risposta di un altro resta';
  assert (select meta->'reactions' from messages where id = '00000000-0000-0000-0000-0000005300a2')
         = '{"00000000-0000-0000-0000-0000000053a2": "🔥"}', 'via solo la sua reazione';
  assert pg_temp.scritto('Resto Fedele') = 1, 'l''avviso su un altro membro resta';
end $$;
rollback;

-- Chi è del Direttivo porta via i suoi messaggi, non quelli del club che ha fatto partire.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000053d1', 'capo53@example.com'),
  ('00000000-0000-0000-0000-0000000053d2', 'vice53@example.com'),
  ('00000000-0000-0000-0000-0000000053a2', 'resta53@example.com');
update profiles set club_role = 'direttivo', display_name = 'CAPO53' where id = '00000000-0000-0000-0000-0000000053d1';
update profiles set club_role = 'direttivo', display_name = 'VICE53' where id = '00000000-0000-0000-0000-0000000053d2';
update profiles set club_role = 'giocatore', display_name = 'RESTA53' where id = '00000000-0000-0000-0000-0000000053a2';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053d1');
insert into messages (channel_id, body, meta)
  select id, 'Avviso di CAPO', '{"type": "announcement"}' from channels where slug = 'main';
insert into formations (id, module, team) values ('00000000-0000-0000-0000-0000005300f1', '4-3-3', 'milanac');
insert into formation_slots (formation_id, slot_index, x, y, label, player_id) values
  ('00000000-0000-0000-0000-0000005300f1', 0, .5, .9, 'POR', '00000000-0000-0000-0000-0000000053a2'),
  ('00000000-0000-0000-0000-0000005300f1', 1, .5, .5, 'CC', '00000000-0000-0000-0000-0000000053d1');
update formations set published_at = now(), published_by = auth.uid() where id = '00000000-0000-0000-0000-0000005300f1';
insert into events (id, type, title, starts_at, team, created_by) values
  ('00000000-0000-0000-0000-0000005300e1', 'amichevole', 'Milan contro Prova', now() + interval '3 days', 'milanac', auth.uid());
update profiles set club_role = 'direttivo', direttivo_roles = array['tornei'] where id = '00000000-0000-0000-0000-0000000053a2';
select delete_my_account();
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert pg_temp.scritto('Avviso di CAPO') = 0, 'l''avviso scritto di suo pugno va via con lui';
  assert (select count(*) from messages where meta->>'type' = 'formation'
          and meta->>'id' = '00000000-0000-0000-0000-0000005300f1' and author_id is null) = 1,
    'la formazione annunciata resta, senza autore';
  assert (select count(*) from messages where meta->>'type' = 'direttivo' and author_id is null
          and meta->>'member' = '00000000-0000-0000-0000-0000000053a2') = 1, 'resta la nomina di un altro';
  assert (select published_at is not null and published_by is null from formations
          where id = '00000000-0000-0000-0000-0000005300f1'), 'la formazione resta pubblicata';
  assert (select count(*) from formation_slots where formation_id = '00000000-0000-0000-0000-0000005300f1'
          and player_id is null) = 1, 'il suo posto in campo resta vuoto, gli altri no';
  assert (select created_by is null from events where id = '00000000-0000-0000-0000-0000005300e1'),
    'l''evento resta senza autore';
end $$;
rollback;

-- Funziona da qualunque stato: iscrizione a metà, regolamento, attesa, sospeso.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
delete from app_config where key = 'signup_approval';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000053b1', 'meta53@example.com'),
  ('00000000-0000-0000-0000-0000000053b2', 'regole53@example.com'),
  ('00000000-0000-0000-0000-0000000053b3', 'attesa53@example.com'),
  ('00000000-0000-0000-0000-0000000053b4', 'sospeso53@example.com');
insert into storage.objects (bucket_id, name)
  select 'avatars', id::text || '/foto_1.jpg' from auth.users where id::text like '%53b_';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b2');
select complete_registration('Rita', 'Regole', 2000, 'REGOLE53', null, array['futuro'], false, null, null, 'DC', 3, 'ps5', null, null, 70, null);
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b3');
select complete_registration('Attilio', 'Attesino', 2000, 'ATTESA53', null, array['futuro'], false, null, null, 'DC', 3, 'ps5', null, null, 70, null);
select accept_rules((select max(number) from rules_versions));
reset role;
select pg_temp.as_user(null);
insert into profile_private (id, first_name, last_name) values ('00000000-0000-0000-0000-0000000053b4', 'Sospirino', 'Sospesi');
update profiles set club_role = 'giocatore', display_name = 'SOSPESO53' where id = '00000000-0000-0000-0000-0000000053b4';
update profiles set active = false where id = '00000000-0000-0000-0000-0000000053b4';
do $$ begin
  assert pg_temp.scritto('Attilio Attesino') = 1 and pg_temp.scritto('Sospirino Sospesi') = 1,
    'richiesta e ingresso con il nome vero';
end $$;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b1');
select delete_my_account();
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b2');
select delete_my_account();
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b3');
select delete_my_account();
select pg_temp.as_user('00000000-0000-0000-0000-0000000053b4');
select delete_my_account();
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert not exists (select 1 from auth.users where id::text like '%53b_'), 'account eliminati da ogni stato';
  assert pg_temp.scritto('Attilio') = 0 and pg_temp.scritto('Sospirino') = 0, 'e nessun nome rimasto';
  assert (select count(*) from storage_cleanup where path like '%53b_/foto_1.jpg') = 4, 'le loro foto in coda';
end $$;
rollback;

-- Il Direttivo rifiuta una richiesta o elimina un membro: resta chi l'ha deciso, nessun nome.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
delete from app_config where key = 'signup_approval';
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000053d1', 'capo53@example.com', '{}'),
  ('00000000-0000-0000-0000-0000000053c1', 'rifiutato53@example.com', '{}'),
  ('00000000-0000-0000-0000-0000000053c2', 'curioso53@example.com', '{"full_name": "Curzio Curioso"}'),
  ('00000000-0000-0000-0000-0000000053c3', 'membro53@example.com', '{}');
update profiles set club_role = 'direttivo', display_name = 'CAPO53' where id = '00000000-0000-0000-0000-0000000053d1';
insert into profile_private (id, first_name, last_name) values ('00000000-0000-0000-0000-0000000053c3', 'Membrino', 'Vecchi');
update profiles set club_role = 'giocatore', display_name = 'MEMBRO53' where id = '00000000-0000-0000-0000-0000000053c3';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053c3');
insert into messages (channel_id, body) select id, 'Scritto da MEMBRO' from channels where slug = 'main';
select pg_temp.as_user('00000000-0000-0000-0000-0000000053c1');
select complete_registration('Rino', 'Rifiutato', 2000, 'RIFIUTO53', null, array['futuro'], false, null, null, 'DC', 3, 'ps5', null, null, 70, null);
select accept_rules((select max(number) from rules_versions));
select pg_temp.as_user('00000000-0000-0000-0000-0000000053d1');
select delete_member_account('00000000-0000-0000-0000-0000000053c1');
select delete_member_account('00000000-0000-0000-0000-0000000053c2');
select delete_member_account('00000000-0000-0000-0000-0000000053c3');
select pg_temp.expect_error($q$select delete_member_account('00000000-0000-0000-0000-0000000053c3')$q$, 'Membro non trovato');
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert pg_temp.scritto('Rino') + pg_temp.scritto('RIFIUTO53') + pg_temp.scritto('Curzio') + pg_temp.scritto('Membrino')
         + pg_temp.scritto('MEMBRO53') + pg_temp.scritto('Scritto da MEMBRO') = 0, 'nessun nome, vero o della carta';
  assert (select array_agg(body order by body) from messages where meta->>'type' = 'account_deleted' and body like 'CAPO53%')
         = array['CAPO53 ha eliminato l''account di un membro.', 'CAPO53 ha eliminato un''iscrizione mai completata.',
                 'CAPO53 ha rifiutato una richiesta d''ingresso.'], 'nella Sala Direttivo resta chi l''ha deciso';
end $$;
rollback;

-- ================================================================ pulizie della notte
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
-- a1 mai completata; a2 si è fermato al regolamento; a3 come a1 ma di 29 giorni fa; a4 ha rifatto
-- l'accesso ieri; a5 ha compilato la carta l'altro ieri; a6 aspetta il Direttivo; a7 e a8 sono
-- stati nel club e il Direttivo li ha rimessi in attesa; a9 è sospeso.
insert into auth.users (id, email)
  select ('00000000-0000-0000-0000-0000000053a' || n)::uuid, 'notte' || n || '@example.com' from generate_series(1, 9) n;
update profiles set created_at = now() - interval '31 days' where id::text like '%53a_';
update profiles set created_at = now() - interval '29 days' where id = '00000000-0000-0000-0000-0000000053a3';
update profiles set registration_completed_at = now() - interval '31 days' where id = '00000000-0000-0000-0000-0000000053a2';
update auth.users set last_sign_in_at = now() - interval '1 day' where id = '00000000-0000-0000-0000-0000000053a4';
update profiles set registration_completed_at = now() - interval '2 days' where id = '00000000-0000-0000-0000-0000000053a5';
update profiles set registration_completed_at = now() - interval '31 days', rules_accepted_version = 2,
  rules_accepted_at = now() - interval '31 days', entry_requested_at = now() - interval '31 days'
  where id = '00000000-0000-0000-0000-0000000053a6';
update profiles set registration_completed_at = now() - interval '31 days', club_role = 'giocatore'
  where id in ('00000000-0000-0000-0000-0000000053a7', '00000000-0000-0000-0000-0000000053a8', '00000000-0000-0000-0000-0000000053a9');
insert into attendance (player_id, date, status, auto) values ('00000000-0000-0000-0000-0000000053a7', current_date - 40, 'assente', true);
insert into messages (channel_id, author_id, body) select id, '00000000-0000-0000-0000-0000000053a8', 'Ci sono' from channels where slug = 'main';
update profiles set club_role = 'pending' where id in ('00000000-0000-0000-0000-0000000053a7', '00000000-0000-0000-0000-0000000053a8');
update profiles set active = false where id = '00000000-0000-0000-0000-0000000053a9';
insert into storage.objects (bucket_id, name, created_at) values
  ('avatars', '00000000-0000-0000-0000-0000000053a1/foto_1.jpg', now() - interval '31 days');
do $$ begin
  assert erase_unfinished_signups() = 2, 'cancellate solo le due iscrizioni ferme da 30 giorni';
  assert (select string_agg(right(id::text, 1), '' order by id) from auth.users where id::text like '%53a_') = '3456789',
    'restano: da meno di 30 giorni, chi è tornato, chi aspetta, chi è stato nel club, chi è sospeso';
  assert exists (select 1 from storage_cleanup where path = '00000000-0000-0000-0000-0000000053a1/foto_1.jpg'),
    'la foto va via con l''iscrizione';
  assert erase_unfinished_signups() = 0, 'la seconda volta non c''è più niente da fare';
end $$;
rollback;

-- I file che nessuno usa più vanno in coda; quelli in uso e quelli appena caricati no.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
delete from storage_cleanup where true;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000053a1', 'file53@example.com');
update profiles set avatar_path = id::text || '/foto_2.jpg' where id = '00000000-0000-0000-0000-0000000053a1';
update profiles set avatar_cutout_path = id::text || '/ritaglio_2.webp' where id = '00000000-0000-0000-0000-0000000053a1';
insert into messages (channel_id, author_id, image_path) select id, '00000000-0000-0000-0000-0000000053a1',
  '00000000-0000-0000-0000-0000000053a1/in_chat.jpg' from channels where slug = 'main';
insert into messages (channel_id, author_id, audio_path, duration_s) select id, '00000000-0000-0000-0000-0000000053a1',
  '00000000-0000-0000-0000-0000000053a1/in_chat.m4a', 5 from channels where slug = 'main';
insert into messages (channel_id, author_id, replay_path) select id, '00000000-0000-0000-0000-0000000053a1',
  '00000000-0000-0000-0000-0000000053a1/in_chat.replay.json' from channels where slug = 'tattiche';
delete from storage.objects where bucket_id in ('avatars', 'chat');
insert into storage.objects (bucket_id, name, created_at)
  select b, '00000000-0000-0000-0000-0000000053a1/' || f, now() - interval '2 hours' from (values
    ('avatars', 'foto_1.jpg'), ('avatars', 'foto_2.jpg'), ('avatars', 'ritaglio_1.webp'), ('avatars', 'ritaglio_2.webp'),
    ('chat', 'in_chat.jpg'), ('chat', 'in_chat.m4a'), ('chat', 'in_chat.replay.json'), ('chat', 'mai_partito.jpg'),
    ('trophies', 'coppa.jpg')) v(b, f);
insert into storage.objects (bucket_id, name, created_at) values
  ('avatars', '00000000-0000-0000-0000-0000000053a1/appena.jpg', now() - interval '5 minutes'),
  ('avatars', '00000000-0000-0000-0000-0000000053ff/di_chi_non_ce_piu.jpg', now() - interval '2 hours'),
  ('avatars', 'cartella_del_club/logo.jpg', now() - interval '2 hours');
do $$ begin
  assert queue_orphan_files() = 4, 'quattro file senza padrone';
  assert (select array_agg(split_part(path, '/', 2) order by path) from storage_cleanup)
         = array['foto_1.jpg', 'mai_partito.jpg', 'ritaglio_1.webp', 'di_chi_non_ce_piu.jpg'], 'solo quelli non usati';
  assert queue_orphan_files() = 0, 'già in coda: non si ripetono';
end $$;
rollback;

-- Una volta sola: la migrazione, rifatta su dati di prima, toglie i nomi di chi non c'è più.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000053a2', 'resta53@example.com');
insert into messages (channel_id, kind, body, meta) select c.id, 'system', v.body, v.meta::jsonb from channels c,
  (values
    ('Richiesta d''ingresso: X (Vecchio Nome). Accettala o rifiutala.', '{"type": "join_request", "member": "00000000-0000-0000-0000-0000000053ff"}'),
    ('Nuovo ingresso: X (Vecchio Nome) · Giocatore.', '{"type": "new_member", "member": "00000000-0000-0000-0000-0000000053ff"}'),
    ('Nuovo ingresso: RESTA (Resto Ancora) · Giocatore.', '{"type": "new_member", "member": "00000000-0000-0000-0000-0000000053a2"}'),
    ('Account di Vecchio Nome eliminato da CAPO53.', '{"type": "account_deleted"}'),
    ('Pausa del club di prova 53.', '{"type": "club_break"}')) v(body, meta)
  where c.slug = 'direttivo';
\ir ../../../../supabase/migrations/0053_difese_e_cancellazioni.sql
do $$ begin
  assert pg_temp.scritto('Vecchio Nome') = 0, 'via i nomi veri di chi non c''è più';
  assert pg_temp.scritto('CAPO53 ha eliminato l''account di un membro.') = 1, 'la nota resta senza nome';
  assert pg_temp.scritto('Resto Ancora') = 1 and pg_temp.scritto('Pausa del club di prova 53') = 1, 'il resto non cambia';
end $$;
rollback;

-- ================================================================ lo spazio del club
-- Gli attacchi di chi ha solo un login (in attesa), di chi è sospeso e di chi non è entrato.
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
-- L'accesso con Google non fallisce mai per una foto con un indirizzo enorme: non si salva.
insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000053e1', 'attesa53@example.com', '{"provider": "google"}',
   jsonb_build_object('full_name', 'In Attesa', 'avatar_url', repeat('x', 10000000)));
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000053e2', 'sospeso53@example.com'),
  ('00000000-0000-0000-0000-0000000053e3', 'membro53@example.com');
update profiles set club_role = 'giocatore' where id in ('00000000-0000-0000-0000-0000000053e2', '00000000-0000-0000-0000-0000000053e3');
update profiles set active = false where id = '00000000-0000-0000-0000-0000000053e2';
delete from storage_cleanup where true;

set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e1');
update profiles set avatar_url = repeat('x', 1000000) where id = auth.uid();
select pg_temp.expect_error($q$update profiles set avatar_path = auth.uid() || '/' || repeat('x', 10000) where id = auth.uid()$q$, 'profiles_avatar_path_len');
do $$ begin
  assert (select display_name = 'IN ATTESA' or display_name = 'In Attesa' from profiles where id = auth.uid()), 'è entrato';
  assert (select avatar_url is null from profiles where id = auth.uid()), 'l''indirizzo della foto non si salva';
end $$;

-- Foto: sei file, poi basta finché non se ne toglie uno. Solo nella propria cartella.
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_1.jpg');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_2.jpg');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_3.jpg');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_4.jpg');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_5.jpg');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_6.jpg');
select pg_temp.expect_error($q$insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_7.jpg')$q$, 'troppe foto');
delete from storage.objects where name = auth.uid() || '/foto_1.jpg';
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_7.jpg');
select pg_temp.expect_error($q$insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000053e3/foto.jpg')$q$, 'row-level security');
select pg_temp.expect_error($q$insert into storage.objects (bucket_id, name) values ('chat', auth.uid() || '/foto.jpg')$q$, 'row-level security');
-- Un file già in coda per la pulizia non occupa il posto.
reset role;
insert into storage_cleanup (bucket, path) values ('avatars', '00000000-0000-0000-0000-0000000053e1/foto_2.jpg');
set local role authenticated;
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_8.jpg');

-- Il telefono si salva solo con la funzione, che ne tiene dieci.
select pg_temp.expect_error($q$insert into device_tokens (token, user_id) values (repeat('x', 100000), auth.uid())$q$, 'row-level security');
select pg_temp.expect_error($q$select register_device_token(repeat('x', 2049), 'android')$q$, 'Token non valido');
select pg_temp.expect_error($q$select register_device_token('  ', 'android')$q$, 'Token non valido');
select register_device_token(repeat('x', 2048), repeat('y', 1000));
select register_device_token('telefono-' || n, 'android') from generate_series(1, 11) n;
select register_device_token('telefono-2', 'android');
select register_device_token('telefono-12', 'android');
update device_tokens set token = repeat('x', 100000);
do $$ begin
  assert (select count(*) from device_tokens) = 10 and (select max(char_length(token)) from device_tokens) < 20,
    'dieci telefoni, e non si modificano a mano';
  assert exists (select 1 from device_tokens where token = 'telefono-2')
     and not exists (select 1 from device_tokens where token = 'telefono-3'), 'restano gli ultimi usati';
end $$;

-- Sospeso: né file né telefoni, ma può togliere i suoi.
reset role;
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000053e2/foto_1.jpg');
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e2');
select pg_temp.expect_error($q$insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_2.jpg')$q$, 'row-level security');
select pg_temp.expect_error($q$select register_device_token('telefono-sospeso', 'android')$q$, 'Le notifiche sono per i membri');
delete from storage.objects where name = auth.uid() || '/foto_1.jpg';
delete from storage.objects where name like '%53e1/%';
delete from device_tokens;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e1');
do $$ begin
  assert (select count(*) from storage.objects) = 7 and (select count(*) from device_tokens) = 10, 'quelli degli altri non si toccano';
end $$;

-- Chi non è entrato: niente.
set local role anon;
select pg_temp.as_user(null);
select pg_temp.expect_error($q$insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000053e1/foto.jpg')$q$, 'row-level security');
select pg_temp.expect_error($q$select register_device_token('telefono-anon', 'android')$q$, 'permission denied');
do $$ begin
  assert (select count(*) from storage.objects) = 0 and (select count(*) from device_tokens) = 0, 'e non legge niente';
end $$;

-- Un membro: foto, messaggi e link con un limite.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e3');
insert into storage.objects (bucket_id, name) values ('avatars', auth.uid() || '/foto_1.jpg');
update profiles set avatar_path = auth.uid() || '/foto_1.jpg' where id = auth.uid();
select pg_temp.expect_error($q$insert into messages (channel_id, body, meta) select id, 'ciao', jsonb_build_object('x', repeat('x', 70000)) from channels where slug = 'main'$q$, 'messages_meta_size');
select pg_temp.expect_error($q$insert into shared_links (category, title, url) values ('musica', 'Lungo', 'https://example.com/' || repeat('x', 1000))$q$, 'shared_links_url_len');
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select file_size_limit from storage.buckets where id = 'avatars') = 1048576, 'foto fino a 1 MB';
end $$;
rollback;

-- ================================================================ i messaggi delle persone
begin;
insert into app_config (key, value) values
  ('signup_mode', 'aperte'), ('notify_url', 'https://example.invalid/notify'), ('notify_secret', 'prova')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) select ('00000000-0000-0000-0000-0000000053' || x)::uuid, x || '53@example.com'
  from unnest(array['d1', 'e1', 'e2', 'e3', 'e4']) x;
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000053d1';
update profiles set club_role = 'giocatore' where id in ('00000000-0000-0000-0000-0000000053e2',
  '00000000-0000-0000-0000-0000000053e3', '00000000-0000-0000-0000-0000000053e4');
update profiles set active = false where id = '00000000-0000-0000-0000-0000000053e2';
select set_config('milanac.now', '2026-12-24 20:00:00+01', true);
delete from net.calls where true;
-- Con l'id del canale già in mano: chi attacca non passa dall'elenco dei canali che vede.
select set_config('prova53.main', id::text, true) from channels where slug = 'main';
create function pg_temp.scrivi_in_main(p_testo text, p_meta jsonb default null, p_quando timestamptz default now()) returns void
language sql as $$
  insert into messages (channel_id, body, meta, created_at)
  values (current_setting('prova53.main')::uuid, p_testo, p_meta, p_quando)
$$;
set local role authenticated;

-- La data è quella del server.
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e3');
select pg_temp.scrivi_in_main('Dal futuro', null, '2099-01-01');
do $$ begin
  assert (select created_at = now() from messages where body = 'Dal futuro'), 'niente messaggi del 2099';
end $$;

-- Con il titolo del club può scrivere solo il server.
do $$
declare t text;
begin
  foreach t in array array['results_reminder', 'join_request', 'new_member', 'special_cards', 'formation', 'club_break',
                           'account_deleted', 'direttivo', 'event_cancelled', 'late_change', 'report', 'altro', ''] loop
    perform pg_temp.expect_error(format('select pg_temp.scrivi_in_main(%L, %L)', 'finto', jsonb_build_object('type', t)),
                                 'non si può scrivere dall''app');
  end loop;
end $$;
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('finto', '{"type": ["join_request"]}')$q$, 'non si può scrivere dall''app');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('finto', '{"type": "announcement"}')$q$, 'row-level security');
select pg_temp.expect_error($q$insert into messages (channel_id, kind, body) select id, 'system', 'finto' from channels where slug = 'main'$q$, 'row-level security');

-- 30 al minuto (uno c'è già), anche eliminandoli subito; gli altri continuano a scrivere.
select pg_temp.scrivi_in_main('raffica ' || n) from generate_series(1, 28) n;
select pg_temp.scrivi_in_main('Chi viene?', '{"type": "poll", "options": ["Io", "No"], "multiple": false}');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('di troppo')$q$, 'Stai scrivendo troppo in fretta');
delete from messages where author_id = auth.uid();
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('di troppo')$q$, 'Stai scrivendo troppo in fretta');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e4');
select pg_temp.scrivi_in_main('Io invece posso');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e3');
select set_config('milanac.now', '2026-12-24 20:01:01+01', true);
select pg_temp.scrivi_in_main('Dopo un minuto');

-- Il Direttivo continua a fare annunci; chi è sospeso, in attesa o non è entrato non scrive niente.
select pg_temp.as_user('00000000-0000-0000-0000-0000000053d1');
select pg_temp.scrivi_in_main('Annuncio vero', '{"type": "announcement"}');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('finto', '{"type": "join_request"}')$q$, 'non si può scrivere dall''app');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e1');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('in attesa')$q$, 'row-level security');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('in attesa', '{"type": "join_request"}')$q$, 'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e2');
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('sospeso')$q$, 'row-level security');
set local role anon;
select pg_temp.as_user(null);
select pg_temp.expect_error($q$select pg_temp.scrivi_in_main('senza accesso')$q$, 'row-level security');
select pg_temp.expect_error($q$select within_limit('message', 1000, interval '1 minute')$q$, 'permission denied');
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e3');
select pg_temp.expect_error($q$select within_limit('message', 1000, interval '1 minute')$q$, 'permission denied');
select pg_temp.expect_error($q$select * from action_counts$q$, 'permission denied');

-- Cinque video proposti al giorno, anche togliendoli; musica e Direttivo non hanno limiti.
insert into shared_links (category, title, url) select 'video', 'Video ' || n, 'https://example.com/' || n from generate_series(1, 5) n;
select pg_temp.expect_error($q$insert into shared_links (category, title, url) values ('video', 'Sesto', 'https://example.com/6')$q$, 'Hai già proposto 5 video');
delete from shared_links where created_by = auth.uid();
select pg_temp.expect_error($q$insert into shared_links (category, title, url) values ('video', 'Sesto', 'https://example.com/6')$q$, 'Hai già proposto 5 video');
insert into shared_links (category, title, url) values ('musica', 'Canzone', 'https://example.com/c');
select set_config('milanac.now', '2026-12-25 20:02:00+01', true);
insert into shared_links (category, title, url) values ('video', 'Il giorno dopo', 'https://example.com/7');
select pg_temp.as_user('00000000-0000-0000-0000-0000000053d1');
insert into shared_links (category, title, url) select 'video', 'Video ' || n, 'https://example.com/d' || n from generate_series(1, 7) n;

-- Stanza vocale aperta e chiusa di continuo: una notifica ogni dieci minuti per canale.
-- Le stanze lasciate dagli altri controlli hanno l'ora vera: dal 25 dicembre 2026 era più avanti di
-- quella fissata qui, e contavano come appena aperte.
reset role;
delete from net.calls where true;
delete from voice_rooms where true;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e3');
do $$
declare main uuid := (select id from channels where slug = 'main'); tattiche uuid := (select id from channels where slug = 'tattiche');
begin
  for i in 1 .. 5 loop
    perform open_voice_room(main);
    perform leave_voice_room((select id from voice_sessions where user_id = auth.uid() and left_at is null));
  end loop;
  perform open_voice_room(tattiche);
  perform set_config('milanac.now', '2026-12-25 20:13:00+01', true);
  perform open_voice_room(main);
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from voice_rooms v join channels c on c.id = v.channel_id
          where c.slug = 'main' and v.opened_by = '00000000-0000-0000-0000-0000000053e3') = 6, 'stanze aperte davvero sei volte';
  assert (select count(*) from net.calls where body->>'kind' = 'voice_room') = 3, 'ma le notifiche sono tre';
end $$;

-- I messaggi del server non cambiano: né la data né il ritmo.
insert into messages (channel_id, kind, body, meta, created_at)
  select c.id, 'system', 'Automatico ' || n, '{"type": "news"}', '2026-01-01' from channels c, generate_series(1, 40) n where c.slug = 'main';
do $$ begin
  assert (select count(*) from messages where body like 'Automatico %' and created_at = '2026-01-01') = 40, 'messaggi automatici liberi';
end $$;
delete from auth.users where id = '00000000-0000-0000-0000-0000000053e3';
do $$ begin
  assert not exists (select 1 from action_counts where user_id = '00000000-0000-0000-0000-0000000053e3'), 'il conto va via con l''account';
end $$;
rollback;

-- ================================================================ password di iscrizione
-- Un estraneo sbaglia 40 volte da otto indirizzi: chi ha la password giusta entra lo stesso.
begin;
select set_config('milanac.now', '', true);
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000053d1', 'capo53@example.com');
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000053d1';
select pg_temp.as_user('00000000-0000-0000-0000-0000000053d1');
select set_signup_password('club-prova-53');
select pg_temp.as_user(null);
delete from app_config where key = 'signup_mode';
create function pg_temp.prova_da(p_ip text, p_password text) returns text language plpgsql as $$
begin
  perform set_config('request.headers', json_build_object('cf-connecting-ip', p_ip)::text, true);
  return request_signup('nuovo53@example.com', p_password);
end $$;
set local role anon;
do $$ begin
  for casa in 1 .. 8 loop
    for i in 1 .. 5 loop
      assert pg_temp.prova_da('198.51.100.' || casa, 'indovino') = 'password_errata', 'sbagliata';
    end loop;
  end loop;
end $$;
-- Chi ha sbagliato 5 volte è fermo, anche con la password giusta.
select pg_temp.expect_error($q$select pg_temp.prova_da('198.51.100.1', 'club-prova-53')$q$, 'riprova tra 15 minuti');
do $$ begin
  assert pg_temp.prova_da('203.0.113.7', 'club-prova-53') = 'ok', 'chi non ha mai sbagliato entra';
  assert pg_temp.prova_da('203.0.113.8', 'indovino') = 'password_errata', 'un indirizzo nuovo ha un tentativo';
end $$;
select pg_temp.expect_error($q$select pg_temp.prova_da('203.0.113.8', 'club-prova-53')$q$, 'riprova tra 15 minuti');
-- Un quarto d'ora dopo riprova, com'è scritto nell'errore, anche se il totale è ancora alto.
reset role;
update signup_password_attempts set at = at - interval '16 minutes' where true;
set local role anon;
do $$ begin
  assert pg_temp.prova_da('203.0.113.8', 'club-prova-53') = 'ok', 'passati 15 minuti si riprova';
end $$;
reset role;
rollback;

-- Nessuno di questi comandi si chiama da fuori, tranne i due che servono all'app.
do $$
declare f text;
begin
  foreach f in array array['erase_account(uuid)', 'erase_unfinished_signups()', 'queue_orphan_files()',
                            'within_limit(text, integer, interval)', 'signup_password_ok(text)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute')
       and not has_function_privilege('authenticated', 'public.' || f, 'execute'), f || ': solo il server';
  end loop;
  foreach f in array array['delete_my_account()', 'delete_member_account(uuid)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute')
       and has_function_privilege('authenticated', 'public.' || f, 'execute'), f || ': solo chi è collegato';
  end loop;
end $$;

-- ================================================================ i trigger da ogni connessione
-- Supabase, dalla pagina Authentication, elimina con il solo schema auth nel percorso.
do $$
declare senza text := (
  select string_agg(p.oid::regprocedure::text, ', ') from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and exists (select 1 from pg_trigger t where t.tgfoid = p.oid)
    and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%'));
begin
  assert senza is null, 'funzioni di trigger senza "set search_path": ' || senza;
end $$;
begin;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000053e1', 'console53@example.com'),
  ('00000000-0000-0000-0000-0000000053e2', 'segnato53@example.com');
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000053e1';
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-0000000053e2';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000053e1');
insert into attendance (player_id, date, status)
  values ('00000000-0000-0000-0000-0000000053e2', current_date, 'presente');
insert into shared_links (id, category, title, url, status, created_by)
  values ('00000000-0000-0000-0000-0000005300e1', 'video', 'Prova', 'https://example.com/v', 'pubblicato',
          '00000000-0000-0000-0000-0000000053e1');
reset role;
select pg_temp.as_user(null);
set local search_path = auth;
delete from auth.users where id = '00000000-0000-0000-0000-0000000053e1';
set local search_path = public;
do $$ begin
  assert (select set_by is null and not auto and status = 'presente' from attendance
          where player_id = '00000000-0000-0000-0000-0000000053e2' and date = current_date), 'la risposta segnata resta';
  assert (select published_by is null and status = 'pubblicato' from shared_links
          where id = '00000000-0000-0000-0000-0000005300e1'), 'il video resta';
end $$;
rollback;
