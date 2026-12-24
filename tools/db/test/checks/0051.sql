-- Controlli della migrazione 0051.
-- Direttivo: Direttore (0d) e DIRETTO (44a3). Giocatori: LIBERO (44a4, MILANAC) e ATTESA
-- (44a1, MILANAC FUTURO). Ogni blocco si annulla da solo (rollback).
create function pg_temp.scrivi(chi uuid, canale text, testo text, m jsonb default null) returns uuid
language sql as $$
  insert into messages (channel_id, author_id, kind, body, meta)
  values ((select id from channels where slug = canale), chi, 'user', testo, m) returning id
$$;
create function pg_temp.non_letti(canale text) returns int language sql as $$
  select unread from chat_overview() o join channels c on c.id = o.channel_id where c.slug = canale
$$;

-- ---------------------------------------------------------------- blocchi
begin;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
insert into channel_reads (channel_id, user_id, last_read_at)
select id, auth.uid(), now() - interval '1 second' from channels where slug = 'main'
on conflict (channel_id, user_id) do update set last_read_at = excluded.last_read_at;
reset role;
select pg_temp.scrivi('00000000-0000-0000-0000-00000000000d', 'main', 'Ci vediamo alle 21');
select pg_temp.scrivi('00000000-0000-0000-0000-0000000044a4', 'main', 'Sei scarso');
update messages set created_at = now() + interval '1 second' where body = 'Sei scarso';
set local role authenticated;
do $$ begin
  assert pg_temp.non_letti('main') = 2, 'prima del blocco: due non letti';
  assert (select last_body from chat_overview() o join channels c on c.id = o.channel_id where c.slug = 'main')
         = 'Sei scarso', 'e l''ultimo messaggio';
end $$;
-- Come lo manda l'app: bloccare due volte non è un errore.
insert into member_blocks (blocked_id) values ('00000000-0000-0000-0000-0000000044a4');
insert into member_blocks (blocked_id) values ('00000000-0000-0000-0000-0000000044a4') on conflict do nothing;
do $$ begin
  assert pg_temp.non_letti('main') = 1, 'i messaggi di chi è bloccato non contano tra i non letti';
  assert (select last_body from chat_overview() o join channels c on c.id = o.channel_id where c.slug = 'main')
         = 'Ci vediamo alle 21', 'né come ultimo messaggio';
end $$;
-- Un avviso ufficiale resta per tutti, anche da un Direttivo bloccato.
insert into member_blocks (blocked_id) values ('00000000-0000-0000-0000-0000000044a3');
reset role;
select pg_temp.scrivi('00000000-0000-0000-0000-0000000044a3', 'main', 'Stasera si gioca alle 22', '{"type": "announcement"}');
select pg_temp.scrivi('00000000-0000-0000-0000-0000000044a3', 'main', 'Due chiacchiere');
set local role authenticated;
do $$ begin
  assert pg_temp.non_letti('main') = 2, 'l''avviso ufficiale conta, il messaggio normale no';
end $$;
-- Togliere il blocco rimette tutto com'era.
delete from member_blocks where blocked_id = '00000000-0000-0000-0000-0000000044a4';
do $$ begin
  assert pg_temp.non_letti('main') = 3, 'sbloccato: i suoi messaggi tornano';
end $$;
-- I blocchi sono di chi li fa: gli altri non li vedono, non li tolgono e non ne scrivono a nome suo.
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert (select count(*) from member_blocks) = 0, 'chi è bloccato non lo sa, neanche nel Direttivo';
  assert pg_temp.non_letti('main') >= 1, 'per gli altri non cambia niente';
end $$;
delete from member_blocks where blocked_id = '00000000-0000-0000-0000-0000000044a3';
select pg_temp.expect_error(
  $q$insert into member_blocks (blocker_id, blocked_id)
     values ('00000000-0000-0000-0000-0000000044a4', '00000000-0000-0000-0000-00000000000d')$q$, 'row-level security');
select pg_temp.expect_error($q$insert into member_blocks (blocked_id) values (auth.uid())$q$, 'member_blocks_non_se_stessi');
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
do $$ begin
  assert (select count(*) from member_blocks) = 1, 'il blocco c''è ancora';
end $$;
-- Con l'account di chi è bloccato sparisce anche il blocco.
reset role;
select pg_temp.as_user(null);
delete from auth.users where id = '00000000-0000-0000-0000-0000000044a3';
do $$ begin
  assert (select count(*) from member_blocks) = 0, 'account eliminato: niente blocchi rimasti';
end $$;
rollback;

-- ---------------------------------------------------------------- segnalazioni
begin;
insert into app_config (key, value) values
  ('notify_url', 'https://example.invalid/functions/v1/notify'), ('notify_secret', 's3greto')
on conflict (key) do update set value = excluded.value;
create temp table ids (nome text primary key, id uuid) on commit drop;
grant select, insert on ids to authenticated;
insert into ids values
  ('offesa', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a4', 'main', 'Sei proprio scarso')),
  ('sondaggio', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a4', 'main', 'Chi è il peggiore?',
                               '{"type": "poll", "options": ["Ugo", "Leo"]}')),
  ('milanac', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a4', 'milanac', 'Solo per noi')),
  ('sala', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a3', 'direttivo', 'Riservato')),
  ('mio', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a1', 'main', 'Scritto da me'));
delete from net.calls;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
select report_content('offese', p_message => (select id from ids where nome = 'offesa'), p_note => '  Lo fa sempre  ');
-- Ripetere non è un errore e non aggiunge niente.
select report_content('spam', p_message => (select id from ids where nome = 'offesa'));
select report_content('molestie', p_message => (select id from ids where nome = 'sondaggio'));
select report_content('altro', p_member => '00000000-0000-0000-0000-0000000044a4', p_note => 'La foto');
select report_content('altro', p_member => '00000000-0000-0000-0000-0000000044a4');
do $$ begin
  assert (select count(*) from content_reports) = 0, 'chi segnala non legge le segnalazioni';
end $$;
-- Gli attacchi: canali che non si vedono (stesso errore di un messaggio che non esiste), messaggi
-- propri o automatici, motivi inventati, scritture e letture dirette, decisioni.
select pg_temp.expect_error($q$select report_content('offese', p_message => (select id from ids where nome = 'milanac'))$q$, 'non c''è più');
select pg_temp.expect_error($q$select report_content('offese', p_message => (select id from ids where nome = 'sala'))$q$, 'non c''è più');
select pg_temp.expect_error($q$select report_content('offese', p_message => gen_random_uuid())$q$, 'non c''è più');
select pg_temp.expect_error($q$select report_content('offese', p_message => (select id from ids where nome = 'mio'))$q$, 'te stesso');
select pg_temp.expect_error($q$select report_content('offese', p_member => auth.uid())$q$, 'te stesso');
select pg_temp.expect_error($q$select report_content('offese')$q$, 'Membro non trovato');
select pg_temp.expect_error($q$select report_content('noia', p_message => (select id from ids where nome = 'offesa'))$q$, 'Scegli il motivo');
select pg_temp.expect_error($q$select report_content(null, p_message => (select id from ids where nome = 'offesa'))$q$, 'Scegli il motivo');
select pg_temp.expect_error(
  $q$insert into content_reports (member_id, reason) values ('00000000-0000-0000-0000-00000000000d', 'offese')$q$,
  'permission denied');
select pg_temp.expect_error($q$select resolve_report(gen_random_uuid(), 'archivia')$q$, 'Solo il Direttivo');
reset role;
do $$
declare r content_reports;
begin
  assert (select count(*) from content_reports) = 3, 'due messaggi e una persona';
  select * into r from content_reports where message_id = (select id from ids where nome = 'offesa');
  assert r.content = 'Sei proprio scarso' and r.reason = 'offese' and r.note = 'Lo fa sempre'
     and r.member_id = '00000000-0000-0000-0000-0000000044a4'
     and r.reporter_id = '00000000-0000-0000-0000-0000000044a1' and r.handled_at is null,
    'copia del testo, motivo, nota, chi e di chi';
  assert (select content from content_reports where message_id = (select id from ids where nome = 'sondaggio'))
         = E'Chi è il peggiore?\n· Ugo\n· Leo', 'di un sondaggio anche le risposte';
  assert (select count(*) from content_reports where message_at is null and content = '' and note = 'La foto') = 1,
    'la persona: una volta sola, senza testo';
  -- Nella Sala Direttivo: un avviso per segnalazione, senza contenuto né nomi, con la notifica.
  assert (select count(*) from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'report' and m.kind = 'system' and m.author_id is null
            and c.slug = 'direttivo') = 3, 'un avviso per ogni segnalazione';
  assert not exists (select 1 from messages where meta->>'type' = 'report'
                     and (body like '%scarso%' or body like '%LIBERO%' or body like '%ATTESA%')),
    'senza contenuto e senza nomi';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 3, 'con la notifica';
end $$;
-- Un messaggio automatico non si segnala.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$select report_content('spam', p_message => (select id from messages where meta->>'type' = 'report' limit 1))$q$,
  'non si può segnalare');
-- La stessa offesa segnalata anche da un altro: niente secondo avviso.
select report_content('offese', p_message => (select id from ids where nome = 'offesa'));
do $$ begin
  assert (select count(*) from messages where meta->>'type' = 'report') = 3, 'lo stesso messaggio avvisa una volta';
  assert (select count(*) from content_reports) = 4, 'il Direttivo le vede tutte';
end $$;
select pg_temp.expect_error($q$select resolve_report((select id from content_reports limit 1), 'cancella')$q$, 'Azione non valida');
select pg_temp.expect_error($q$select resolve_report(gen_random_uuid(), 'archivia')$q$, 'non trovata');
-- Elimina: via il messaggio, chiuse tutte e due le segnalazioni, la copia resta.
select resolve_report((select id from content_reports where reason = 'offese' and reporter_id <> auth.uid()), 'elimina');
do $$ begin
  assert not exists (select 1 from messages where id = (select id from ids where nome = 'offesa')), 'messaggio eliminato';
  assert (select count(*) from content_reports where outcome = 'elimina' and handled_by = auth.uid()
          and handled_at is not null and message_id is null and content = 'Sei proprio scarso') = 2,
    'chiuse tutte le segnalazioni di quel messaggio, con la copia';
end $$;
-- Già decisa: la stessa scelta va bene, un'altra no (deciderebbe due volte).
select resolve_report((select id from content_reports where outcome = 'elimina' limit 1), 'elimina');
select pg_temp.expect_error(
  $q$select resolve_report((select id from content_reports where outcome = 'elimina' limit 1), 'sospendi')$q$, 'ha già deciso');
-- Archivia: non cambia niente.
select resolve_report((select id from content_reports where message_at is null), 'archivia');
do $$ begin
  assert (select active from profiles where id = '00000000-0000-0000-0000-0000000044a4'), 'archiviata: resta nel club';
end $$;
-- Sospendi: via il messaggio e la persona non legge più i dati del club.
select resolve_report((select id from content_reports where reason = 'molestie'), 'sospendi');
do $$ begin
  assert not (select active from profiles where id = '00000000-0000-0000-0000-0000000044a4'), 'sospeso';
  assert not exists (select 1 from messages where id = (select id from ids where nome = 'sondaggio')), 'messaggio eliminato';
end $$;
-- Un sospeso non segnala e non blocca; chi non è collegato nemmeno.
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error($q$select report_content('offese', p_member => '00000000-0000-0000-0000-00000000000d')$q$, 'Solo i membri');
select pg_temp.expect_error($q$insert into member_blocks (blocked_id) values ('00000000-0000-0000-0000-00000000000d')$q$, 'row-level security');
select pg_temp.as_user(null);
select pg_temp.expect_error($q$select report_content('offese', p_member => '00000000-0000-0000-0000-00000000000d')$q$, 'Solo i membri');
reset role;
-- L'account di chi ha segnalato: la segnalazione resta, senza il suo nome.
delete from auth.users where id = '00000000-0000-0000-0000-0000000044a1';
do $$ begin
  assert (select count(*) from content_reports where reporter_id is null) = 3, 'senza chi ha segnalato';
end $$;
-- L'account di chi è stato segnalato: spariscono segnalazioni e copia del testo.
delete from auth.users where id = '00000000-0000-0000-0000-0000000044a4';
do $$ begin
  assert (select count(*) from content_reports) = 0, 'nessuna copia rimasta';
end $$;
rollback;

-- Segnalato un membro del Direttivo: non lo sa e non decide, finché c'è un altro a cui tocca.
begin;
create temp table ids (nome text primary key, id uuid) on commit drop;
grant select on ids to authenticated;
insert into ids values
  ('capo', pg_temp.scrivi('00000000-0000-0000-0000-0000000044a3', 'main', 'Decido io'));
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select report_content('molestie', p_message => (select id from ids where nome = 'capo'));
reset role;
insert into ids select 'segnalazione', id from content_reports;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert (select count(*) from content_reports) = 0, 'chi è segnalato non la vede';
  assert not exists (select 1 from messages where meta->>'type' = 'report')
     and not exists (select 1 from chat_overview() where last_type = 'report'),
    'e in Sala non trova l''avviso, nemmeno nell''anteprima';
end $$;
select pg_temp.expect_error($q$select resolve_report((select id from ids where nome = 'segnalazione'), 'archivia')$q$, 'non trovata');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from content_reports) = 1, 'la vede l''altro';
  assert (select count(*) from messages where meta->>'type' = 'report') = 1, 'e in Sala trova l''avviso';
end $$;
-- Rimasto solo lui, la segnalazione la guarda lui: meglio di nessuno. Sospendersi non può.
reset role;
select pg_temp.as_user(null);
update profiles set active = false where club_role = 'direttivo' and id <> '00000000-0000-0000-0000-0000000044a3';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert (select count(*) from content_reports) = 1, 'unico Direttivo: la vede';
  assert (select count(*) from messages where meta->>'type' = 'report') = 1, 'con l''avviso';
end $$;
select pg_temp.expect_error($q$select resolve_report((select id from ids where nome = 'segnalazione'), 'sospendi')$q$, 'almeno un membro del Direttivo');
do $$ begin
  assert (select handled_at from content_reports) is null, 'e la segnalazione resta aperta';
  assert exists (select 1 from messages where body = 'Decido io'), 'con il messaggio al suo posto';
end $$;
select resolve_report((select id from ids where nome = 'segnalazione'), 'archivia');
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select report_content('offese', p_member => '00000000-0000-0000-0000-0000000044a3');
reset role;
do $$ begin
  assert (select count(*) from messages where meta->>'type' = 'report') = 2, 'unico Direttivo: l''avviso arriva';
end $$;
rollback;

-- Chi viene sospeso mentre è nella stanza vocale: al segno di vita successivo è fuori.
begin;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select open_voice_room((select id from channels where slug = 'main'));
create temp table sessione on commit drop as
  select id from voice_sessions where user_id = auth.uid() and left_at is null;
do $$ begin
  assert voice_heartbeat((select id from sessione)), 'membro: è dentro';
end $$;
reset role;
select pg_temp.as_user(null);
update profiles set active = false where id = '00000000-0000-0000-0000-0000000044a4';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
do $$ begin
  assert not voice_heartbeat((select id from sessione)), 'sospeso: il segno di vita risponde di no';
end $$;
reset role;
rollback;

-- Lo stesso per chi non è più del Direttivo: dalla stanza della Sala Direttivo si esce.
begin;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
select open_voice_room((select id from channels where slug = 'direttivo'));
create temp table sessione on commit drop as
  select id from voice_sessions where user_id = auth.uid() and left_at is null;
reset role;
select pg_temp.as_user(null);
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-0000000044a3';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert is_member() and not voice_heartbeat((select id from sessione)), 'non più del Direttivo: è fuori';
end $$;
reset role;
rollback;

-- Al massimo 10 segnalazioni al giorno a testa.
begin;
create temp table ids on commit drop as
  select pg_temp.scrivi('00000000-0000-0000-0000-0000000044a4', 'main', 'Messaggio ' || n) as id, n
  from generate_series(1, 11) n;
grant select on ids to authenticated;
select set_config('milanac.now', '2030-04-08 21:00 Europe/Rome', true);
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
select report_content('spam', p_message => id) from ids where n <= 10;
select pg_temp.expect_error($q$select report_content('spam', p_message => (select id from ids where n = 11))$q$, '10 segnalazioni');
select set_config('milanac.now', '2030-04-09 21:01 Europe/Rome', true);
select report_content('spam', p_message => (select id from ids where n = 11));
reset role;
do $$ begin
  assert (select count(*) from content_reports) = 11, 'il giorno dopo si segnala di nuovo';
end $$;
rollback;

-- ---------------------------------------------------------------- parole non ammesse
begin;
do $$ begin
  assert not exists (select 1 from app_config where key = 'parole_vietate'), 'nessuna parola di serie';
end $$;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error($q$select banned_words()$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select set_banned_words(array['ciao'])$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert banned_words() = '{}', 'elenco vuoto';
  assert set_banned_words(array[' Scèmo ', 'scemo', 'testa   di RAPA', '', '?!']) = array['scemo', 'testa di rapa'],
    'minuscole, senza accenti, spazi né doppioni';
  assert banned_words() = array['scemo', 'testa di rapa'], 'salvate';
end $$;
select pg_temp.expect_error($q$select set_banned_words(array['a'])$q$, 'da 2 a 40');
select pg_temp.expect_error($q$select set_banned_words(array(select 'parola' || n from generate_series(1, 101) n))$q$, 'Al massimo 100');
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body) select id, 'Che SCÈMO!!' from channels where slug = 'main'$q$, 'non ammessa');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body) select id, E'Sei una testa\ndi rapa.' from channels where slug = 'main'$q$, 'non ammessa');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, meta) select id, 'Chi vince?', '{"type": "poll", "options": ["Noi", "Lo scemo"]}'
     from channels where slug = 'main'$q$, 'non ammessa');
-- Solo la parola intera.
insert into messages (channel_id, body) select id, 'Una scemenza, testa bassa e pedalare' from channels where slug = 'main';
reset role;
-- I messaggi automatici non si fermano mai.
insert into messages (channel_id, author_id, kind, body) select id, null, 'system', 'Tornei: scemo vince' from channels where slug = 'main';
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert set_banned_words(null) = '{}', 'elenco svuotato';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
insert into messages (channel_id, body) select id, 'Che scemo' from channels where slug = 'main';
reset role;
do $$ begin
  assert not exists (select 1 from app_config where key = 'parole_vietate'), 'e la riga sparisce';
end $$;
rollback;

do $$ begin
  assert not has_function_privilege('anon', 'public.report_content(text, uuid, uuid, text)', 'execute')
     and not has_function_privilege('anon', 'public.resolve_report(uuid, text)', 'execute')
     and not has_function_privilege('anon', 'public.banned_words()', 'execute')
     and not has_function_privilege('anon', 'public.set_banned_words(text[])', 'execute')
     and not has_function_privilege('authenticated', 'public.plain_words(text)', 'execute')
     and has_function_privilege('authenticated', 'public.report_content(text, uuid, uuid, text)', 'execute')
     and has_function_privilege('authenticated', 'public.resolve_report(uuid, text)', 'execute')
     and has_function_privilege('authenticated', 'public.chat_overview()', 'execute'),
    'le funzioni si chiamano solo da collegati';
end $$;
