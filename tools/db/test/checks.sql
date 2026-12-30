-- Controlli sulle regole del database (RLS, trigger, notifiche), eseguiti dopo tutte le migrazioni.
-- Utenti finti: D = Direttivo, G = Giocatore, P = in attesa.
\set ON_ERROR_STOP 1

create function pg_temp.expect_error(stmt text, expected text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    if sqlerrm ilike '%' || expected || '%' then return; end if;
    raise exception 'Errore diverso da quello atteso per [%]: %', stmt, sqlerrm;
  end;
  raise exception 'Doveva fallire ma è riuscito: %', stmt;
end $$;

create function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
end $$;

-- Il giorno delle prove sulle presenze: oggi se è un giorno feriale, altrimenti il lunedì
-- dopo (le serate del club sono dal lunedì al venerdì: nel fine settimana senza eventi non
-- partono promemoria né assenze).
create function pg_temp.giorno() returns date language sql as $$
  select d + case extract(isodow from d)::int when 6 then 2 when 7 then 1 else 0 end
  from (select (now() at time zone 'Europe/Rome')::date as d) x
$$;

-- Fissa "adesso" (app_now) a un orario italiano del giorno delle prove: le presenze
-- chiudono alle 18:30.
create function pg_temp.at_rome(t text) returns void language plpgsql as $$
begin
  perform set_config('milanac.now',
    (((pg_temp.giorno())::text || ' ' || t)::timestamp at time zone 'Europe/Rome')::text,
    false);
end $$;

-- L'approvazione dei nuovi iscritti (0044) è accesa di serie: i controlli fino a quelli
-- dell'approvazione la tengono spenta, così chi accetta il regolamento entra subito.
insert into app_config (key, value) values ('signup_approval', 'off')
on conflict (key) do update set value = excluded.value;

-- ---------------------------------------------------------------- regolamento ufficiale 2026 (0033)
-- Dopo le migrazioni: la versione 1 (l'organigramma della vecchia app, 0016) e la 2 con il
-- regolamento 2026, uguale alla bozza, e la storia nuova.
do $$
declare
  v jsonb := (select snapshot from rules_versions where number = 2);
begin
  assert (select count(*) from rules_versions) = 2, 'due versioni: quella della 0016 e il 2026';
  assert (select max(number) from rules_versions) = 2, 'il 2026 è l''ultima versione';
  assert (select published_by from rules_versions where number = 2) is null,
    'pubblicata dalla migrazione, non da un membro';
  assert (select array_agg(e->>'title' order by i) from jsonb_array_elements(v) with ordinality t(e, i))
    = array['Regolamento ufficiale 2026', 'Organigramma', '1. Presenza e Comunicazione',
            '2. Comportamento e Disciplina', '3. Dinamiche di Gioco',
            '4. Gestione della Squadra e Sanzioni', '5. Candidature Staff & Obiettivi'],
    'i 7 articoli del 2026, in ordine e con i titoli del documento';
  assert (select array_agg(array(select jsonb_object_keys(e) order by 1)::text) from jsonb_array_elements(v) e)
    = array_fill('{body,title}'::text, array[7]), 'stessa forma della fotografia di publish_rules()';
  assert v = (select jsonb_agg(jsonb_build_object('title', a.title, 'body', a.body)
                               order by a.sort_order, a.updated_at) from rules_articles a),
    'la bozza è il regolamento pubblicato';
  -- L'organigramma: una riga "ETICHETTA: valore" per ruolo (nell'app diventa un elenco).
  assert (select bool_and(l ~ '^[A-ZÀ-Ý0-9 /.&-]{3,60}:\s*\S')
          from jsonb_array_elements(v) e, regexp_split_to_table(e->>'body', '\n') l
          where e->>'title' = 'Organigramma'), 'organigramma come elenco';
  assert (select e->>'body' from jsonb_array_elements(v) e where e->>'title' = 'Organigramma')
    like '%RESPONSABILE TECNICO / TATTICO: Fabio Ruggieri%RESPONSABILE IT: Francesco De Vietro',
    'organigramma 2026';
  -- Il grassetto (**testo**) si chiude sempre sulla stessa riga.
  assert (select bool_and((length(l) - length(replace(l, '**', ''))) / 2 % 2 = 0)
          from jsonb_array_elements(v) e, regexp_split_to_table(e->>'body', '\n') l),
    'grassetto chiuso';
  assert (select e->>'body' from jsonb_array_elements(v) e where e->>'title' like '5. %')
    like '%**BENVENUTO IN FAMIGLIA!**', 'in chiusura il benvenuto';
  -- Come nel documento: le tre righe in grassetto in cima, poi la citazione; l'orario delle
  -- serate in grassetto; l'apostrofo tipografico di "L’ambizione".
  assert (select e->>'body' from jsonb_array_elements(v) e where e->>'title' = 'Regolamento ufficiale 2026')
    like E'**MILANAC**\n**MILANAC FUTURO**\n**MILANO SIAMO NOI**\n\n“I nostri colori%',
    'in cima MILANAC, MILANAC FUTURO e MILANO SIAMO NOI';
  assert (select e->>'body' from jsonb_array_elements(v) e where e->>'title' like '1. %')
    like '**Disponibilità:** Le sessioni di allenamento, il campionato, i vari tornei e le amichevoli '
         'si tengono dal **LUNEDÌ AL VENERDÌ dalle ore 21:30 alle 23:30.**' || E'\n%',
    'l''orario delle serate in grassetto';
  assert (select e->>'body' from jsonb_array_elements(v) e where e->>'title' like '5. %')
    like '%**Obiettivi e Visione del Club:** L’ambizione del Club%', 'L’ambizione';
  assert (select content from pages where slug = 'storia')
    like '%nasce nel 2025 da un''idea di Fabio Ruggieri, Giuseppe Ruggieri e Christian Rizzi%',
    'la storia nuova';
  assert (select content from pages where slug = 'storia') like '%il rosso, il nero ed il bianco.',
    'i colori sociali: rosso, nero e bianco';
  assert (select count(*) from net.calls) = 0, 'senza la funzione notify nessuna chiamata';
end $$;
-- Rilanciata non pubblica di nuovo; se l'ultima versione è diversa (es. pubblicata dopo dal
-- Direttivo) pubblica quella dopo con la notifica "rules", come publish_rules(), e rimette
-- bozza e storia.
begin;
insert into app_config (key, value) values
  ('notify_url', 'https://example.invalid/functions/v1/notify'), ('notify_secret', 's3greto');
\i supabase/migrations/0033_regolamento_2026.sql
do $$ begin
  assert (select max(number) from rules_versions) = 2, 'rilanciata non crea un''altra versione';
  assert (select count(*) from net.calls) = 0, 'e non manda la notifica';
end $$;
insert into rules_versions (number, snapshot) values (3, '[{"title": "Art. 1", "body": "Altro."}]');
insert into rules_articles (sort_order, title, body) values (9, 'Bozza', 'Da togliere.');
update pages set content = 'Un''altra storia.' where slug = 'storia';
\i supabase/migrations/0033_regolamento_2026.sql
do $$ begin
  assert (select max(number) from rules_versions) = 4, 'versione dopo l''ultima';
  assert (select snapshot from rules_versions where number = 4)
         = (select snapshot from rules_versions where number = 2), 'di nuovo il regolamento 2026';
  assert (select count(*) from rules_articles) = 7, 'la bozza è di nuovo il 2026';
  assert (select content from pages where slug = 'storia') like '%il rosso, il nero ed il bianco.',
    'la storia rimessa';
  assert (select count(*) from net.calls where body->>'kind' = 'rules' and body->>'version' = '4') = 1
         and (select count(*) from net.calls) = 1, 'una notifica del nuovo regolamento';
  assert (select headers->>'x-milanac-secret' from net.calls) = 's3greto', 'come le altre notifiche';
end $$;
rollback;

-- Password di iscrizione (0037): dopo le migrazioni le iscrizioni sono chiuse, finché il
-- Direttivo non imposta la password. Le prove qui sotto creano gli account direttamente,
-- quindi le riaprono dall'editor SQL (signup_mode = 'aperte'); la regola ha le sue prove in fondo.
do $$ begin
  assert signup_status() = 'chiuse', 'senza password di iscrizione: chiuse';
  assert not exists (select 1 from app_config where key = 'signup_password_hash'),
    'nessuna password scritta dalla migrazione';
end $$;
select pg_temp.expect_error(
  $q$insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000370c0', 'chiuse@example.com')$q$,
  'serve la password del club');
insert into app_config (key, value) values ('signup_mode', 'aperte');
do $$ begin
  assert signup_status() = 'aperte', 'iscrizioni aperte per le prove';
end $$;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000d', 'd@example.com', '{"full_name": "Direttore"}'),
  ('00000000-0000-0000-0000-00000000000a', 'g@example.com', '{"name": "Giocatore"}'),
  ('00000000-0000-0000-0000-00000000000b', 'p@example.com', '{}');

do $$ begin
  assert (select count(*) from profiles where club_role = 'pending') = 3, 'profili creati in attesa';
  assert (select display_name from profiles where id = '00000000-0000-0000-0000-00000000000b') = 'p',
    'nome dalla mail';
end $$;

-- Il primo Direttivo si nomina dall'editor SQL (auth.uid() nullo).
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-00000000000d';

set role authenticated;

-- In attesa: vede solo se stesso, non può promuoversi.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
do $$ begin
  assert (select count(*) from profiles) = 1, 'chi è in attesa vede solo il proprio profilo';
end $$;
select pg_temp.expect_error(
  $q$update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-00000000000a'$q$,
  'Solo il Direttivo');

-- Il Direttivo approva.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-00000000000a') = 'giocatore',
    'approvazione del Direttivo';
end $$;

-- Token dei dispositivi: ognuno solo i propri, e si salvano solo con la funzione.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select register_device_token('tok-g', 'android');
select pg_temp.expect_error(
  $q$insert into device_tokens (token, user_id) values ('tok-x', '00000000-0000-0000-0000-00000000000d')$q$,
  'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from device_tokens) = 0, 'i token altrui non sono visibili';
  assert (select count(*) from app_config) = 0, 'app_config non leggibile dalle app';
end $$;
select pg_temp.expect_error($q$select public.notify_push('{}')$q$, 'permission denied');

-- Formazione: il giocatore non può pubblicare, il Direttivo sì; la pubblicazione chiama "notify".
reset role;
insert into app_config (key, value) values
  ('notify_url', 'https://example.invalid/functions/v1/notify'), ('notify_secret', 's3greto');
set role authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into formations (id, module, is_current) values ('00000000-0000-0000-0000-0000000000f1', '4-3-3', true);
insert into formation_slots (formation_id, slot_index, x, y, label, player_id)
  values ('00000000-0000-0000-0000-0000000000f1', 0, .5, .9, 'POR', '00000000-0000-0000-0000-00000000000a');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
update formations set published_at = now() where id = '00000000-0000-0000-0000-0000000000f1';
do $$ begin
  assert (select published_at from formations) is null, 'il giocatore non pubblica (RLS)';
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update formations set published_at = now(), published_by = '00000000-0000-0000-0000-00000000000d'
  where id = '00000000-0000-0000-0000-0000000000f1';
update formations set module = '4-4-2' where id = '00000000-0000-0000-0000-0000000000f1';

reset role;
do $$ begin
  assert (select count(*) from net.calls) = 1, 'una sola notifica: solo alla pubblicazione';
  assert (select body->>'kind' from net.calls) = 'formation', 'notifica di tipo formazione';
  assert (select headers->>'x-milanac-secret' from net.calls) = 's3greto', 'segreto nell''header';
  assert (select count(*) from messages m join channels c on c.id = m.channel_id
          where c.slug = 'comunicazioni' and m.kind = 'system' and m.meta->>'type' = 'formation') = 1,
    'formazione annunciata in Comunicazioni';
  assert (select body from messages where meta->>'type' = 'formation')
         like 'Formazione MILANAC (4-3-3): POR Giocatore%', 'testo dell''annuncio';
end $$;

-- Eliminazione account: profilo e token spariscono, la formazione resta.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
reset role;
delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  assert (select count(*) from device_tokens) = 0, 'token rimossi con l''account';
  assert (select player_id from formation_slots) is null, 'posto in formazione liberato';
end $$;

-- Squadre: le decide il Direttivo; il giocatore non può cambiarle né riattivarsi.
select pg_temp.as_user(null);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000c', 'c@example.com');
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-00000000000c';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
do $$ begin
  assert (select teams from profiles where id = '00000000-0000-0000-0000-00000000000c') = array['milanac'],
    'squadra predefinita MILANAC';
end $$;
select pg_temp.expect_error(
  $q$update profiles set teams = array['milanac', 'futuro'] where id = '00000000-0000-0000-0000-00000000000c'$q$,
  'Solo il Direttivo');
update profiles set gamertag = 'Nuovo_Tag' where id = '00000000-0000-0000-0000-00000000000c';

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set teams = array['futuro'], active = false where id = '00000000-0000-0000-0000-00000000000c';
select pg_temp.expect_error(
  $q$update profiles set teams = array['primavera'] where id = '00000000-0000-0000-0000-00000000000c'$q$,
  'profiles_teams_check');
select pg_temp.expect_error(
  $q$update profiles set teams = '{}' where id = '00000000-0000-0000-0000-00000000000c'$q$,
  'profiles_teams_check');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.expect_error(
  $q$update profiles set active = true where id = '00000000-0000-0000-0000-00000000000c'$q$,
  'Solo il Direttivo');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into formations (module, is_current, team) values ('4-4-2', true, 'futuro');
insert into events (type, title, starts_at, team) values ('torneo', 'Coppa', now(), 'futuro');
insert into events (type, title, starts_at) values ('allenamento', 'Allenamento', now());
insert into matches (kind, opponent, played_at, team) values ('amichevole', 'Rivali', now(), 'futuro');
select pg_temp.expect_error(
  $q$insert into matches (kind, opponent, played_at, team) values ('amichevole', 'X', now(), 'altro')$q$,
  'matches_team_check');
reset role;
do $$ begin
  assert (select gamertag from profiles where id = '00000000-0000-0000-0000-00000000000c') = 'Nuovo_Tag',
    'il giocatore modifica i propri dati personali';
  assert (select count(*) from formations where team = 'milanac') = 1, 'formazione esistente in MILANAC';
end $$;

-- Link condivisi: lettura membri, ognuno modifica i propri, il Direttivo tutti.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from shared_links where category = 'musica') = 5, 'link musica iniziali';
end $$;
reset role;
select pg_temp.as_user(null);
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'e1@example.com'),
  ('00000000-0000-0000-0000-0000000000e2', 'e2@example.com');
update profiles set club_role = 'giocatore' where id in ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2');
set role authenticated;
reset role;
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
-- Un giocatore propone un video (anche se chiede "pubblicato", resta una proposta).
insert into shared_links (category, title, url, tag, status) values ('video', 'Build ATT', 'https://youtu.be/abc', 'ATT', 'pubblicato');
select pg_temp.expect_error(
  $q$insert into shared_links (category, title, url, created_by) values ('video', 'X', 'https://x.it', '00000000-0000-0000-0000-00000000000d')$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$insert into shared_links (category, title, url) values ('video', 'X', 'javascript:alert(1)')$q$,
  'shared_links_url_check');
select pg_temp.expect_error(
  $q$insert into shared_links (category, title, url) values ('build', 'X', 'https://x.it')$q$,
  'shared_links_category_check');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
update shared_links set title = 'Rubato' where tag = 'ATT';
delete from shared_links where category = 'musica';
do $$ begin
  assert (select count(*) from shared_links where tag = 'ATT') = 0, 'la proposta altrui non si vede';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select title from shared_links where tag = 'ATT') = 'Build ATT', 'un altro membro non modifica';
  assert (select status from shared_links where tag = 'ATT') = 'proposto', 'il giocatore può solo proporre';
  assert (select count(*) from shared_links where category = 'musica') = 5, 'un membro non cancella i link altrui';
end $$;
-- Il Direttivo pubblica: da quel momento lo vedono tutti.
update shared_links set status = 'pubblicato' where tag = 'ATT';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert (select count(*) from shared_links where tag = 'ATT') = 1, 'video pubblicato visibile a tutti';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select published_by from shared_links where tag = 'ATT') = '00000000-0000-0000-0000-00000000000d',
    'chi ha pubblicato';
end $$;
delete from shared_links where tag = 'ATT';
do $$ begin
  assert (select count(*) from shared_links where category = 'video') = 0, 'il Direttivo cancella';
end $$;
reset role;
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'video_proposed') = 1, 'avviso della proposta';
  assert (select count(*) from net.calls where body->>'kind' = 'video_published') = 1, 'avviso della pubblicazione';
end $$;

-- Carta FUT: il giocatore imposta stile e piattaforma; l'overall lo decide il Direttivo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update profiles set play_style = 'Finalizzatore', platform = 'ps5'
  where id = '00000000-0000-0000-0000-0000000000e1';
select pg_temp.expect_error(
  $q$update profiles set overall = 84 where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'Solo il Direttivo');
select pg_temp.expect_error(
  $q$update profiles set platform = 'switch' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'profiles_platform_check');
-- Non può cambiare la carta di un altro.
update profiles set play_style = 'Rubato' where id = '00000000-0000-0000-0000-0000000000e2';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$update profiles set overall = 120 where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'profiles_overall_check');
update profiles set overall = 86 where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select overall from profiles where id = '00000000-0000-0000-0000-0000000000e1') = 86,
    'il Direttivo imposta l''overall';
  assert (select play_style from profiles where id = '00000000-0000-0000-0000-0000000000e2') is null,
    'nessuno modifica la carta altrui';
end $$;

-- Tattiche: le pubblica solo il Direttivo, le leggono i membri.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$insert into tactics (title) values ('Pressing alto')$q$, 'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into tactics (title, module, description, image_path) values ('Pressing alto', '4-3-3', 'Linea alta', 'x.jpg');
insert into storage.objects (bucket_id, name) values ('tactics', 'x.jpg');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$insert into storage.objects (bucket_id, name) values ('tactics', 'y.jpg')$q$, 'row-level security');
do $$ begin
  assert (select count(*) from tactics) = 1, 'il membro legge le tattiche';
  assert (select count(*) from storage.objects where bucket_id = 'tactics') = 1, 'il membro vede le immagini';
end $$;
reset role;

-- Chat: lettura/scrittura dei membri, messaggi di sistema dalle presenze, non letti.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
insert into messages (channel_id, body) select id, 'Ciao a tutti' from channels where slug = 'main';
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, kind) select id, 'finto', 'system' from channels where slug = 'main'$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, author_id) select id, 'a nome di altri', '00000000-0000-0000-0000-00000000000d' from channels where slug = 'main'$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body) select id, '   ' from channels where slug = 'main'$q$,
  'messages_check');
-- Una presenza di stasera (le risposte sono aperte alle 17:00) non produce messaggi in chat.
select pg_temp.at_rome('17:00');
insert into attendance (player_id, date, status)
values ('00000000-0000-0000-0000-0000000000e1', pg_temp.giorno(), 'presente');
insert into channel_mutes (channel_id) select id from channels where slug = 'tattiche';

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$
declare o record;
begin
  assert (select count(*) from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'attendance') = 0, 'niente messaggi automatici per le presenze';
  assert (select count(*) from channels where slug in ('presenze', 'fantacalcio')) = 0, 'canali Presenze e Fantacalcio spariti';
  select * into o from chat_overview() where channel_id = (select id from channels where slug = 'main');
  assert o.unread = 1 and o.last_body = 'Ciao a tutti', 'non letti e ultimo messaggio per il Direttivo';
  assert (select count(*) from channel_mutes) = 0, 'i silenziati altrui non sono visibili';
end $$;
insert into channel_reads (channel_id) select id from channels where slug = 'main';
do $$ begin
  assert (select unread from chat_overview() where channel_id = (select id from channels where slug = 'main')) = 0,
    'letto dopo channel_reads';
end $$;
-- Il Direttivo può eliminare i messaggi altrui; l'autore solo i propri.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
delete from messages where body = 'Ciao a tutti';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from messages where body = 'Ciao a tutti') = 1, 'un altro membro non elimina';
end $$;
delete from messages where body = 'Ciao a tutti';
reset role;
do $$ begin
  assert (select count(*) from messages where body = 'Ciao a tutti') = 0, 'il Direttivo elimina';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 1, 'una notifica per messaggio';
end $$;

-- Tornei: li gestisce il Direttivo; eliminando un torneo le partite restano.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$insert into tournaments (name) values ('Coppa finta')$q$, 'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into tournaments (id, name, organizer, url, team)
values ('00000000-0000-0000-0000-0000000000a1', 'FVPA Serie B', 'FVPA', 'https://fvpa.it', 'milanac');
insert into tournament_standings (tournament_id, team_name, won, drawn, lost, is_us)
values ('00000000-0000-0000-0000-0000000000a1', 'MILANAC', 3, 1, 0, true);
select pg_temp.expect_error(
  $q$insert into tournaments (name, url) values ('X', 'ftp://x')$q$, 'tournaments_url_check');
insert into matches (kind, opponent, played_at, tournament_id)
values ('torneo', 'Dinamo', now(), '00000000-0000-0000-0000-0000000000a1');
delete from tournaments where id = '00000000-0000-0000-0000-0000000000a1';
reset role;
do $$ begin
  assert (select count(*) from tournament_standings) = 0, 'classifica eliminata con il torneo';
  assert (select count(*) from matches where opponent = 'Dinamo' and tournament_id is null) = 1,
    'la partita resta senza torneo';
end $$;

-- Profilo: ognuno aggiorna i propri dati e carica la foto solo nella propria cartella.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update profiles set city = 'Milano', nationality = 'IT',
  preferred_foot = 'sinistro', avatar_path = '00000000-0000-0000-0000-0000000000e1/foto.jpg'
  where id = '00000000-0000-0000-0000-0000000000e1';
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000000e1/foto.jpg');
select pg_temp.expect_error(
  $q$insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000000e2/foto.jpg')$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$update profiles set avatar_path = '00000000-0000-0000-0000-0000000000e2/foto.jpg' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'profiles_avatar_path_check');
select pg_temp.expect_error(
  $q$update profiles set nationality = 'Italia' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'profiles_nationality_check');
update profiles set city = 'Roma' where id = '00000000-0000-0000-0000-0000000000e2';
reset role;
do $$ begin
  assert (select city from profiles where id = '00000000-0000-0000-0000-0000000000e1') = 'Milano', 'dati salvati';
  assert (select city from profiles where id = '00000000-0000-0000-0000-0000000000e2') is null, 'dati altrui intoccabili';
end $$;

-- Sala Direttivo: il canale riservato e i suoi messaggi sono invisibili ai giocatori.
select set_config('test.canale_direttivo', (select id::text from channels where slug = 'direttivo'), false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into messages (channel_id, body) select id, 'Riunione segreta' from channels where slug = 'direttivo';
insert into messages (channel_id, body, meta)
  select id, 'Stasera si gioca alle 22', '{"type": "announcement"}' from channels where slug = 'main';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (select count(*) from channels where slug = 'direttivo') = 0, 'canale riservato invisibile';
  assert (select count(*) from messages where body = 'Riunione segreta') = 0, 'messaggi riservati invisibili';
  assert (select count(*) from chat_overview() o join channels c on c.id = o.channel_id) = 4,
    'il riepilogo mostra solo i canali visibili';
  assert (select count(*) from messages where body = 'Stasera si gioca alle 22') = 1, 'avviso visibile a tutti';
end $$;
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body) values (current_setting('test.canale_direttivo')::uuid, 'intruso')$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, meta) select id, 'finto avviso', '{"type": "announcement"}' from channels where slug = 'main'$q$,
  'row-level security');
reset role;
do $$ begin
  assert (select count(*) from channels where direttivo_only) = 1, 'canale Sala Direttivo creato';
end $$;

-- Statistiche di sempre per i traguardi (niente più voti).
reset role;
select pg_temp.as_user(null);
delete from net.calls;
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000b1', 'torneo', 'Dinamo', now(), 'milanac', 2, 1),
       ('00000000-0000-0000-0000-0000000000b2', 'torneo', 'Futura', now() + interval '1 day', 'milanac', null, null);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert (player_stats('00000000-0000-0000-0000-0000000000e1')->>'presences')::int = 1, 'presenze di sempre';
  assert (player_stats('00000000-0000-0000-0000-0000000000e1')->>'late')::int = 0, 'ritardi di sempre';
end $$;
-- Risultato inserito → una notifica alla squadra.
reset role;
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update matches set goals_for = 1, goals_against = 1 where id = '00000000-0000-0000-0000-0000000000b2';
update matches set notes = 'bella partita' where id = '00000000-0000-0000-0000-0000000000b2';
reset role;
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'match_result') = 1,
    'una sola notifica per risultato';
end $$;

-- Registrazione: dati completi, password del Direttivo, regolamento da accettare.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
-- La password del club, solo per il test (l'hash vero sta nella migrazione).
update app_config set value = crypt('prova-test', gen_salt('bf')) where key = 'direttivo_password_hash';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'r1@example.com'),
  ('00000000-0000-0000-0000-0000000000a2', 'r2@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  assert (select count(*) from rules_versions) = 2, 'chi si registra legge il regolamento (versione 2, il 2026)';
  assert (select count(*) from pages where slug = 'storia') = 1, 'e la storia del club';
end $$;
select pg_temp.expect_error($q$select accept_rules(2)$q$, 'Completa prima');
select pg_temp.expect_error(
  $q$select complete_registration('', 'Rossi', 1995, 'ROSSI', null, array['milanac'], false, null, null, 'ATT', 9, 'ps5', '{}')$q$,
  'Nome non valido');
select pg_temp.expect_error(
  $q$select complete_registration('Mario', 'Rossi', 1995, 'NOME TROPPO LUNGO!', null, array['milanac'], false, null, null, 'ATT', 9, 'ps5', '{}')$q$,
  'massimo 14');
select pg_temp.expect_error(
  $q$select complete_registration('Mario', 'Rossi', 1995, 'ROSSI', null, array['milanac', 'futuro'], false, null, null, 'ATT', 9, 'ps5', '{}')$q$,
  'una sola squadra');
select complete_registration('Mario', 'Rossi', 1995, ' Rossi ', 'Forza Milan', array['milanac'], false, null, null, 'ATT', 9, 'ps5', '{"skin": 2}');
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 'pending',
    'ancora fuori finché non accetta il regolamento';
  assert (select display_name from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 'Rossi', 'nome sulla carta';
  assert (select overall from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 60, 'overall iniziale 60';
  assert (select count(*) from events) = 0, 'chi non è entrato non legge i dati del club';
end $$;
select pg_temp.expect_error($q$select accept_rules(7)$q$, 'non aggiornata');
select pg_temp.expect_error(
  $q$update profiles set requested_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000000a1'$q$,
  'Solo il Direttivo');
select accept_rules(2);
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 'giocatore', 'entrato come giocatore';
  assert (select rules_accepted_version from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 2, 'versione accettata';
  assert (select count(*) from events) >= 1, 'da membro legge i dati del club';
end $$;
select pg_temp.expect_error($q$select publish_rules()$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select set_direttivo_password('prova-test', 'nuova-password')$q$, 'Solo il Direttivo');

-- Direttivo: serve la password del club; può stare in entrambe le squadre.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  assert (select complete_registration('Fabio', 'Bianchi', 1990, 'BIANCHI', null, array['milanac', 'futuro'], true, 'sbagliata', array['capitano'], 'CC', 10, 'ps5', '{}'))
         = 'password_errata', 'password del Direttivo sbagliata';
  assert (select requested_role from profiles where id = '00000000-0000-0000-0000-0000000000a2') = 'giocatore',
    'con la password sbagliata non si chiede il Direttivo';
end $$;
select pg_temp.expect_error(
  $q$select complete_registration('Fabio', 'Bianchi', 1990, 'BIANCHI', null, array['milanac', 'futuro'], true, 'prova-test', '{}', 'CC', 10, 'ps5', '{}')$q$,
  'almeno un ruolo');
select complete_registration('Fabio', 'Bianchi', 1990, 'BIANCHI', null, array['futuro', 'milanac', 'milanac'], true, 'prova-test', array['capitano', 'presenze'], 'CC', 10, 'ps5', '{}');
select accept_rules(2);
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000a2') = 'direttivo', 'entrato nel Direttivo';
  assert (select teams from profiles where id = '00000000-0000-0000-0000-0000000000a2') = array['milanac', 'futuro'],
    'squadre in ordine, senza doppioni';
  assert (select direttivo_roles from profiles where id = '00000000-0000-0000-0000-0000000000a2') = array['capitano', 'presenze'], 'etichette';
end $$;
-- Nuova versione del regolamento: notifica a tutti e nuova accettazione.
insert into rules_articles (sort_order, title, body) values (7, 'Art. 6 – Presenze', 'Rispondi entro le 18:30.');
do $$ begin
  assert (select publish_rules()) = 3, 'versione 3';
end $$;
reset role;
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'rules') = 1, 'notifica del nuovo regolamento';
  assert (select jsonb_array_length(snapshot) from rules_versions where number = 3) = 8, 'otto articoli nella versione 3';
  assert (select snapshot->7->>'title' from rules_versions where number = 3) = 'Art. 6 – Presenze', 'il nuovo in fondo';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_error($q$select accept_rules(2)$q$, 'non aggiornata');
select accept_rules(3);
do $$ begin
  assert (select rules_accepted_version from profiles where id = '00000000-0000-0000-0000-0000000000a1') = 3, 'riaccettata la versione 3';
  assert (select count(*) from rules_articles) = 0, 'la bozza non si legge dai giocatori';
end $$;
-- Cambio della password del club.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
select pg_temp.expect_error($q$select set_direttivo_password('sbagliata', 'nuova-password')$q$, 'non corretta');
select pg_temp.expect_error($q$select set_direttivo_password('prova-test', 'corta')$q$, 'almeno 8');
select set_direttivo_password('prova-test', 'nuova-password');
reset role;
do $$ begin
  assert check_direttivo_password('nuova-password'), 'nuova password attiva';
  assert not check_direttivo_password('prova-test'), 'vecchia password disattivata';
end $$;

-- Presenze: nota obbligatoria per il ritardo, risposte chiuse alle 18:30, promemoria alle 18:00
-- e assenze automatiche alle 18:30 (anche per i giorni successivi si risponde in anticipo).
reset role;
select pg_temp.as_user(null);
delete from net.calls;
set role authenticated;
select pg_temp.at_rome('17:00');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select pg_temp.expect_error(
  $q$insert into attendance (player_id, date, status, arrival_time) values ('00000000-0000-0000-0000-0000000000e2', pg_temp.giorno(), 'ritardo', '21:50')$q$,
  'attendance_late_note_check');
insert into attendance (player_id, date, status, arrival_time, note)
values ('00000000-0000-0000-0000-0000000000e2', pg_temp.giorno(), 'ritardo', '21:50', 'Traffico');
insert into attendance (player_id, date, status)
values ('00000000-0000-0000-0000-0000000000e2', pg_temp.giorno() + 1, 'presente');
-- 18:05: il promemoria va solo a chi non ha risposto per stasera (D, a1, a2).
select pg_temp.at_rome('18:05');
reset role;
select pg_temp.as_user(null);
select attendance_tick();
select attendance_tick();
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'attendance_reminder') = 1, 'un solo promemoria';
  assert (select jsonb_array_length(body->'users') from net.calls where body->>'kind' = 'attendance_reminder') = 3,
    'promemoria a chi non ha risposto';
  assert (select count(*) from attendance where auto) = 0, 'prima delle 18:30 nessuna assenza automatica';
end $$;
-- 18:31: i giocatori non cambiano più nulla; il Direttivo sì (e resta registrato).
set role authenticated;
select pg_temp.at_rome('18:31');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
update attendance set status = 'presente', note = null
  where player_id = '00000000-0000-0000-0000-0000000000e2' and date = pg_temp.giorno();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_error(
  $q$insert into attendance (player_id, date, status) values ('00000000-0000-0000-0000-0000000000a1', pg_temp.giorno(), 'presente')$q$,
  'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select status from attendance where player_id = '00000000-0000-0000-0000-0000000000e2'
          and date = pg_temp.giorno()) = 'ritardo', 'dopo le 18:30 il giocatore non modifica';
end $$;
update attendance set status = 'presente', note = null
  where player_id = '00000000-0000-0000-0000-0000000000e2' and date = pg_temp.giorno();
reset role;
select pg_temp.as_user(null);
select attendance_tick();
select attendance_tick();
do $$ begin
  assert (select status from attendance where player_id = '00000000-0000-0000-0000-0000000000e2'
          and date = pg_temp.giorno()) = 'presente', 'il Direttivo corregge dopo le 18:30';
  assert (select set_by from attendance where player_id = '00000000-0000-0000-0000-0000000000e2'
          and date = pg_temp.giorno()) = '00000000-0000-0000-0000-00000000000d',
    'la correzione del Direttivo resta registrata';
  assert (select count(*) from attendance where auto) = 3, 'assenze automatiche per chi non ha risposto';
  assert (select count(*) from net.calls where body->>'kind' = 'attendance_auto_absent') = 1, 'un solo avviso di assenza';
  assert (select jsonb_array_length(body->'users') from net.calls where body->>'kind' = 'attendance_auto_absent') = 3,
    'avviso a chi è risultato assente';
  assert (select count(*) from daily_jobs) = 2, 'lavori del giorno segnati una volta sola';
  assert (select count(*) from attendance where player_id = '00000000-0000-0000-0000-0000000000e2' and auto) = 0,
    'chi ha risposto non è assente d''ufficio';
end $$;
-- L'assenza automatica la corregge solo il Direttivo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
update attendance set status = 'presente'
  where player_id = '00000000-0000-0000-0000-0000000000a1' and date = pg_temp.giorno();
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select auto from attendance where player_id = '00000000-0000-0000-0000-0000000000a1'
          and date = pg_temp.giorno()), 'il giocatore non toglie l''assenza automatica';
end $$;
update attendance set status = 'presente'
  where player_id = '00000000-0000-0000-0000-0000000000a1' and date = pg_temp.giorno();
reset role;
do $$ begin
  assert (select not auto and set_by = '00000000-0000-0000-0000-00000000000d' from attendance
          where player_id = '00000000-0000-0000-0000-0000000000a1' and date = pg_temp.giorno()),
    'corretta dal Direttivo';
  assert (select count(*) from cron.job where jobname = 'presenze' and schedule = '* * * * *') = 1,
    'controllo delle presenze ogni minuto';
end $$;
select set_config('milanac.now', '', false);

-- Eventi: alla creazione parte la notifica alla squadra (o a tutti).
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into events (type, title, starts_at, team) values ('amichevole', 'Amichevole vs Rivali', now() + interval '2 days', 'milanac');
reset role;
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'event') = 1, 'notifica del nuovo evento';
end $$;

-- Canali di squadra: chi è solo in una squadra non vede l'altra; in Comunicazioni scrive solo il Direttivo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (select count(*) from channels where slug = 'milanac') = 1, 'la propria squadra si vede';
  assert (select count(*) from channels where slug = 'futuro') = 0, 'l''altra squadra no';
  assert (select count(*) from channels where slug = 'comunicazioni') = 1, 'Comunicazioni per tutti';
  assert (select count(*) from channels where slug = 'main' and name = 'Generale') = 1, 'canale Generale';
end $$;
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body) select id, 'intruso' from channels where slug = 'comunicazioni'$q$,
  'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  assert (select count(*) from channels where slug in ('milanac', 'futuro')) = 2, 'il Direttivo vede entrambe le squadre';
end $$;
insert into messages (channel_id, body) select id, 'Domenica si gioca alle 22' from channels where slug = 'comunicazioni';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (select count(*) from messages where body = 'Domenica si gioca alle 22') = 1, 'le comunicazioni si leggono';
end $$;
reset role;

-- Notizie: un avviso per gli aggiornamenti di FC 27 (a tutti) e per le console (per piattaforma),
-- al massimo uno ogni 12 ore per tipo; le notizie vecchie non avvisano.
delete from net.calls;
insert into news (source, category, title, url, published_at) values
  ('EA', 'aggiornamenti', 'Title Update 3', 'https://ea.com/tu3', now()),
  ('GN', 'aggiornamenti', 'Title Update 3 (ripresa)', 'https://gn.it/tu3', now()),
  ('GN', 'aggiornamenti', 'Vecchia patch', 'https://gn.it/old', now() - interval '10 days');
insert into news (source, category, title, url, published_at, platform) values
  ('GN', 'console', 'PS5: aggiornamento di sistema 10.02', 'https://gn.it/ps5', now(), 'ps5'),
  ('GN', 'console', 'Console senza piattaforma', 'https://gn.it/console', now(), null);
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'news') = 2, 'un avviso per FC 27 e uno per PS5';
  assert (select notified_at is not null from news where url = 'https://ea.com/tu3'), 'avvisata';
  assert (select notified_at is null from news where url = 'https://gn.it/tu3'), 'ripresa non avvisata';
  assert (select notified_at is null from news where url = 'https://gn.it/old'), 'vecchia non avvisata';
end $$;
select pg_temp.expect_error(
  $q$insert into news (source, category, title, url, platform) values ('GN', 'console', 'X', 'https://gn.it/x3', 'switch')$q$,
  'news_platform_check');

-- Chat (Fase 3): si risponde solo nello stesso canale, vocali fino a 2 minuti, foto e vocali
-- scadono dopo 60 giorni e i file finiscono in coda per la pulizia.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
insert into messages (id, channel_id, audio_path, duration_s)
  select '00000000-0000-0000-0000-0000000000c1', id, '00000000-0000-0000-0000-0000000000e1/voce.m4a', 30
  from channels where slug = 'main';
select pg_temp.expect_error(
  $q$insert into messages (channel_id, audio_path) select id, '00000000-0000-0000-0000-0000000000e1/x.m4a' from channels where slug = 'main'$q$,
  'messages_audio_duration_check');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, audio_path, duration_s) select id, '00000000-0000-0000-0000-0000000000e1/x.m4a', 121 from channels where slug = 'main'$q$,
  'messages_voice_duration_check');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, audio_path, duration_s, replay_path) select id, '00000000-0000-0000-0000-0000000000e1/x.m4a', 301, '00000000-0000-0000-0000-0000000000e1/x.json' from channels where slug = 'main'$q$,
  'messages_duration_s_check');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
insert into messages (channel_id, body, reply_to)
  select id, 'Bel vocale', '00000000-0000-0000-0000-0000000000c1' from channels where slug = 'main';
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, reply_to) select id, 'altro canale', '00000000-0000-0000-0000-0000000000c1' from channels where slug = 'milanac'$q$,
  'stesso canale');
insert into messages (channel_id, body, image_path, expires_at)
  select id, 'foto', '00000000-0000-0000-0000-0000000000e2/foto.jpg', now() + interval '10 years'
  from channels where slug = 'main';
do $$ begin
  assert (select expires_at between now() + interval '59 days' and now() + interval '61 days'
          from messages where id = '00000000-0000-0000-0000-0000000000c1'), 'il vocale scade dopo 60 giorni';
  assert (select expires_at between now() + interval '59 days' and now() + interval '61 days'
          from messages where body = 'foto'), 'anche la foto scade dopo 60 giorni (la scadenza non si sceglie)';
  assert (select expires_at is null from messages where body = 'Bel vocale'), 'il testo non scade';
  assert (select last_has_image and not last_has_audio from chat_overview()
          where channel_id = (select id from channels where slug = 'main')), 'riepilogo con foto e vocali';
end $$;
delete from messages where body = 'foto';
reset role;
select set_config('milanac.now', (now() + interval '61 days')::text, false);
do $$ begin
  assert (select count(*) from storage_cleanup where bucket = 'chat'
          and path = '00000000-0000-0000-0000-0000000000e2/foto.jpg') = 1, 'foto del messaggio eliminato in coda';
  assert expire_attachments() = 1, 'un allegato scaduto';
  assert (select audio_path is null and expired_at is not null and body is null
          from messages where id = '00000000-0000-0000-0000-0000000000c1'), 'il messaggio resta senza il vocale';
  assert (select count(*) from storage_cleanup) = 2, 'file in coda per la pulizia';
  assert (select count(*) from net.calls where body->>'kind' = 'cleanup') = 1, 'la pulizia dei file è stata chiesta';
  assert (select count(*) from cron.job where jobname = 'allegati-scaduti') = 1, 'pulizia notturna programmata';
end $$;
select set_config('milanac.now', '', false);

-- Carte speciali: la blu elettrico è automatica (tripletta; tre partite ufficiali di fila senza
-- subire gol); le nero/oro le assegna il Direttivo, una per reparto, con l'annuncio in Comunicazioni.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
update profiles set field_position = 'POR' where id = '00000000-0000-0000-0000-0000000000e2';
update profiles set field_position = 'DC' where id = '00000000-0000-0000-0000-0000000000e1';
update formation_slots set player_id = '00000000-0000-0000-0000-0000000000e2'
  where formation_id = '00000000-0000-0000-0000-0000000000f1' and slot_index = 0;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
-- Il portiere si sceglie a mano: la formazione non è stata pubblicata quel giorno (0048).
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, scorers, goalkeeper_id)
values ('00000000-0000-0000-0000-0000000000b3', 'torneo', 'Lupi', now() + interval '2 days', 'milanac', 4, 0, 'Rossi (3), e1',
  '00000000-0000-0000-0000-0000000000e2');
update matches set scorers = 'Rossi (3), e1 (1)' where id = '00000000-0000-0000-0000-0000000000b3';
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000000b3')
         = '00000000-0000-0000-0000-0000000000e2', 'portiere scelto dal Direttivo';
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'blu' and player_id = '00000000-0000-0000-0000-0000000000a1' and reparto = 'ATT'
          and bonus = 5 and reason = 'Tripletta contro Lupi') = 1, 'blu elettrico per la tripletta';
  assert (select count(*) from special_cards) = 1, 'una sola carta (la correzione dei marcatori non la raddoppia)';
  assert (select ends_at - starts_at from special_cards) = interval '7 days', 'la carta dura una settimana';
end $$;
-- Il giocatore legge le carte ma non le assegna.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3', '[]')$q$, 'Solo il Direttivo');
select pg_temp.expect_error(
  $q$insert into special_cards (player_id, kind, reparto) values ('00000000-0000-0000-0000-0000000000e1', 'nero_oro', 'DIF')$q$,
  'row-level security');
do $$ begin
  assert (select count(*) from special_cards) = 1, 'le carte si leggono';
end $$;
-- Il Direttivo assegna: reparto dalla posizione in campo, bonus da +1 a +5, un premiato per reparto.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3', '[{"player_id": "00000000-0000-0000-0000-00000000000c", "bonus": 5}]')$q$,
  'non è della squadra');
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3', '[{"player_id": "00000000-0000-0000-0000-00000000000d", "bonus": 5}]')$q$,
  'Reparto sconosciuto');
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3', '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "bonus": 6}]')$q$,
  'bonus');
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3', '[{"player_id": "00000000-0000-0000-0000-0000000000e1"}, {"player_id": "00000000-0000-0000-0000-0000000000e2", "reparto": "DIF"}]')$q$,
  'per reparto');
select pg_temp.expect_error(
  $q$select assign_special_cards((select id from matches where opponent = 'Dinamo' and goals_for is null), '[]')$q$,
  'prima il risultato');
do $$ begin
  assert assign_special_cards('00000000-0000-0000-0000-0000000000b3',
    '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "bonus": 4},
      {"player_id": "00000000-0000-0000-0000-0000000000a1", "bonus": 5},
      {"player_id": "00000000-0000-0000-0000-0000000000e2"}]') = 2,
    'due carte nero/oro nuove (Rossi tiene la blu)';
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'nero_oro') = 2,
    'nero/oro per portiere e difensore';
  assert (select body from messages where meta->>'type' = 'special_cards')
         like 'Carte speciali della _ª giornata (MILANAC 4–0 Lupi): POR e2 +5, DIF e1 +4. Blu elettrico: Rossi (tripletta contro Lupi).',
    'annuncio in Comunicazioni';
  -- Nuova assegnazione: chi non è più in elenco perde la carta, i bonus si aggiornano, l'annuncio resta uno.
  assert assign_special_cards('00000000-0000-0000-0000-0000000000b3',
    '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "bonus": 2}]') = 0, 'nessuna carta nuova';
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'nero_oro') = 1,
    'la carta del portiere è stata tolta';
  assert (select bonus from special_cards where player_id = '00000000-0000-0000-0000-0000000000e1') = 2, 'bonus aggiornato';
  assert (select count(*) from messages where meta->>'type' = 'special_cards') = 1, 'un solo annuncio per partita';
  assert (select body from messages where meta->>'type' = 'special_cards') like '%: DIF e1 +2. Blu elettrico: Rossi%',
    'annuncio aggiornato';
end $$;
-- Portiere: la terza partita ufficiale di fila senza subire gol vale la blu; le amichevoli non contano.
insert into matches (kind, opponent, played_at, team, goals_for, goals_against, goalkeeper_id)
values ('torneo', 'Orsi', now() + interval '3 days', 'milanac', 1, 0, '00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert (select count(*) from special_cards where player_id = '00000000-0000-0000-0000-0000000000e2' and kind = 'blu') = 0,
    'due partite senza subire gol non bastano';
end $$;
insert into matches (kind, opponent, played_at, team, goals_for, goals_against, goalkeeper_id)
values ('amichevole', 'Amici', now() + interval '3 days 1 hour', 'milanac', 3, 0, '00000000-0000-0000-0000-0000000000e2');
insert into matches (kind, opponent, played_at, team, goals_for, goals_against, goalkeeper_id)
values ('torneo', 'Aquile', now() + interval '4 days', 'milanac', 2, 0, '00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert (select count(*) from special_cards where player_id = '00000000-0000-0000-0000-0000000000e2' and kind = 'blu'
          and reparto = 'POR' and reason = 'Tre partite di fila senza subire gol') = 1, 'blu elettrico al portiere';
end $$;
reset role;
do $$ begin
  -- match_number non è più chiamabile dall'app: si controlla da amministratore.
  assert (select body from messages where meta->>'type' = 'special_cards')
         like 'Carte speciali della ' || match_number('00000000-0000-0000-0000-0000000000b3') || 'ª giornata%',
    'numero della giornata nell''annuncio';
  assert match_number('00000000-0000-0000-0000-0000000000b3') between 1 and 3, 'numero della giornata';
  assert (select count(*) from net.calls where body->>'kind' = 'special_card') = 4,
    'un avviso per ogni carta ricevuta (blu Rossi, nero/oro e1 ed e2, blu portiere)';
  assert (select count(*) from net.calls where body->>'kind' = 'special_cards_week') = 1,
    'avviso alla squadra solo quando arrivano carte nuove (non per un bonus corretto)';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 0,
    'l''annuncio delle carte non manda l''avviso generico della chat';
  assert (select count(*) from net.calls where body->>'kind' = 'match_result') = 4, 'una notifica per ogni risultato';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (player_stats('00000000-0000-0000-0000-0000000000a1')->>'blu')::int = 1, 'carte blu nelle statistiche';
  assert (player_stats('00000000-0000-0000-0000-0000000000e1')->>'nero_oro')::int = 1, 'carte nero/oro nelle statistiche';
end $$;
reset role;

-- Tornei: la foto (o il logo) la carica solo il Direttivo, nella cartella del torneo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into tournaments (id, name, team) values ('00000000-0000-0000-0000-0000000000a9', 'Coppa Rossonera', 'milanac');
insert into storage.objects (bucket_id, name) values ('tournaments', '00000000-0000-0000-0000-0000000000a9/logo.jpg');
update tournaments set image_path = '00000000-0000-0000-0000-0000000000a9/logo.jpg'
  where id = '00000000-0000-0000-0000-0000000000a9';
select pg_temp.expect_error(
  $q$update tournaments set image_path = 'altrove/logo.jpg' where id = '00000000-0000-0000-0000-0000000000a9'$q$,
  'tournaments_image_path_check');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$insert into storage.objects (bucket_id, name) values ('tournaments', '00000000-0000-0000-0000-0000000000a9/altra.jpg')$q$,
  'row-level security');
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'tournaments') = 1, 'il membro vede la foto del torneo';
  assert (select image_path from tournaments where id = '00000000-0000-0000-0000-0000000000a9') like '%/logo.jpg', 'foto salvata';
end $$;
reset role;

-- Lavagna tattica: gli schemi con la lavagna li salva il Direttivo; il replay in chat dura
-- fino a 5 minuti (i vocali normali 2) e scade dopo 3 giorni.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into tactics (title, module, team, board)
values ('Uscita dal basso', '4-3-3', 'milanac', '{"module": "4-3-3", "tokens": [{"id": "k1", "x": 0.5, "y": 0.9}], "arrows": [], "heat": []}');
select pg_temp.expect_error(
  $q$insert into tactics (title, team) values ('X', 'primavera')$q$, 'tactics_team_check');
select pg_temp.expect_error(
  $q$insert into tactics (title, board) values ('X', '[1, 2]')$q$, 'tactics_board_check');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update tactics set board = '{}' where title = 'Uscita dal basso';  -- ignorato dalle policy
do $$ begin
  assert (select board->>'module' from tactics where title = 'Uscita dal basso') = '4-3-3',
    'il giocatore legge la lavagna ma non la modifica';
end $$;
-- Replay: audio fino a 5 minuti più il file delle azioni; un vocale normale resta a 2 minuti.
select pg_temp.expect_error(
  $q$insert into messages (channel_id, audio_path, duration_s) select id, '00000000-0000-0000-0000-0000000000e1/v.m4a', 200 from channels where slug = 'tattiche'$q$,
  'messages_voice_duration_check');
insert into messages (id, channel_id, audio_path, duration_s, replay_path, meta)
  select '00000000-0000-0000-0000-0000000000c9', id, '00000000-0000-0000-0000-0000000000e1/replay.m4a', 200,
         '00000000-0000-0000-0000-0000000000e1/replay.json', '{"type": "replay", "title": "Uscita dal basso"}'
  from channels where slug = 'tattiche';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select expires_at between now() + interval '2 days 23 hours' and now() + interval '3 days 1 hour'
          from messages where id = '00000000-0000-0000-0000-0000000000c9'), 'il replay scade dopo 3 giorni';
  assert (select last_type from chat_overview() where channel_id = (select id from channels where slug = 'tattiche')) = 'replay',
    'il riepilogo dice che l''ultimo messaggio è un replay';
end $$;
reset role;
delete from net.calls;
select set_config('milanac.now', (now() + interval '4 days')::text, false);
do $$ begin
  assert expire_attachments() = 1, 'il replay scaduto';
  assert (select replay_path is null and audio_path is null and expired_at is not null
          from messages where id = '00000000-0000-0000-0000-0000000000c9'), 'il messaggio resta senza i file';
  assert (select count(*) from storage_cleanup where path like '%/replay.%') = 2, 'audio e azioni in coda';
end $$;
select set_config('milanac.now', '', false);

-- Stanza vocale: una per canale, avviso solo all'apertura, si chiude quando esce l'ultimo;
-- chi sparisce senza uscire viene fatto uscire dal controllo di pg_cron; minuti del mese.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
select set_config('milanac.now', '', false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select open_voice_room((select id from channels where slug = 'futuro'))$q$, 'non disponibile');
select set_config('test.stanza', open_voice_room((select id from channels where slug = 'main'))::text, false);
do $$ begin
  assert (select open_voice_room((select id from channels where slug = 'main'))::text) = current_setting('test.stanza'),
    'aprendo di nuovo si entra nella stessa stanza';
  assert (select count(*) from voice_sessions where left_at is null) = 1, 'una sessione attiva';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select set_config('test.sessione_e2', join_voice_room(current_setting('test.stanza')::uuid, 12345)::text, false);
select voice_heartbeat(current_setting('test.sessione_e2')::uuid, true);
do $$ begin
  assert (select count(*) from voice_sessions where room_id = current_setting('test.stanza')::uuid and left_at is null) = 2,
    'due dentro';
  assert (select muted from voice_sessions where id = current_setting('test.sessione_e2')::uuid), 'muto registrato';
  assert (select agora_uid from voice_sessions where id = current_setting('test.sessione_e2')::uuid) = 1428969133,
    'uid Agora calcolato dal server (lo stesso dell''app), non quello passato';
end $$;
select leave_voice_room(current_setting('test.sessione_e2')::uuid);
do $$ begin
  assert (select closed_at is null from voice_rooms where id = current_setting('test.stanza')::uuid),
    'la stanza resta aperta finché c''è qualcuno';
end $$;
reset role;
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'voice_room') = 1, 'un solo avviso di stanza aperta';
  assert (select count(*) from cron.job where jobname = 'stanze-vocali') = 1, 'controllo delle stanze ogni minuto';
end $$;
-- Dieci minuti dopo e1 non ha più dato segni di vita: esce d'ufficio e la stanza si chiude.
select set_config('milanac.now', (now() + interval '10 minutes')::text, false);
select voice_tick();
do $$ begin
  assert (select count(*) from voice_sessions where left_at is null) = 0, 'sessione abbandonata chiusa';
  assert (select closed_at is not null from voice_rooms where id = current_setting('test.stanza')::uuid), 'stanza chiusa';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert voice_minutes() between 1 and 11, 'minuti del mese contati';
  assert voice_minutes(date '2001-01-01') = 0, 'nessun minuto in un altro mese';
end $$;
select pg_temp.expect_error(
  $q$select join_voice_room(current_setting('test.stanza')::uuid)$q$, 'chiusa');
reset role;
select set_config('milanac.now', '', false);

-- ---------------------------------------------------------------- regolamento d'ingresso (0021)
-- Chi pubblica una versione la ha già accettata (la 3 l'ha pubblicata a2).
reset role;
do $$ begin
  assert (select rules_accepted_version from profiles where id = '00000000-0000-0000-0000-0000000000a2') = 3,
    'chi pubblica ha già accettato la versione';
end $$;
-- Con una versione pubblicata non si entra senza accettarla.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_error($q$select enter_club()$q$, 'regolamento da accettare');
reset role;
-- Senza nessuna versione: si entra con il ruolo richiesto, poi il primo del Direttivo pubblica.
begin;
delete from rules_versions;
update app_config set value = crypt('prova-test', gen_salt('bf')) where key = 'direttivo_password_hash';
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a3', 'r3@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
select pg_temp.expect_error($q$select enter_club()$q$, 'Completa prima');
select complete_registration('Gigi', 'Verdi', 1999, 'VERDI', null, array['milanac'], true, 'prova-test', array['capitano'], 'CC', 8, 'ps5', '{}');
select enter_club();
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000a3') = 'direttivo',
    'senza regolamento si entra con il ruolo richiesto';
  assert (select rules_accepted_version from profiles where id = '00000000-0000-0000-0000-0000000000a3') is null,
    'nessuna versione accettata';
end $$;
select enter_club();  -- ripetibile
insert into rules_articles (sort_order, title, body) values (0, 'Art. 1 – Ingresso', 'Benvenuto nel club.');
do $$ begin
  assert (select publish_rules()) = 1, 'prima versione';
  assert (select rules_accepted_version from profiles where id = '00000000-0000-0000-0000-0000000000a3') = 1,
    'chi pubblica la prima versione la ha accettata';
end $$;
select pg_temp.expect_error($q$select enter_club()$q$, 'regolamento da accettare');
reset role;
rollback;

-- ---------------------------------------------------------------- sicurezza (0022)
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);
update app_config set value = crypt('prova-test', gen_salt('bf')) where key = 'direttivo_password_hash';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1', 'f1@example.com'),
  ('00000000-0000-0000-0000-0000000000f2', 'f2@example.com');
-- f1 è nel Direttivo, poi viene rimosso (active = false): perde subito i poteri.
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000000f1';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  assert is_direttivo(), 'Direttivo attivo';
end $$;
reset role;
update profiles set active = false where id = '00000000-0000-0000-0000-0000000000f1';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  assert not is_direttivo(), 'il Direttivo rimosso non ha più poteri';
end $$;
select pg_temp.expect_error(
  $q$insert into matches (kind, opponent, played_at) values ('amichevole', 'Intrusi', now())$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$update profiles set active = true where id = '00000000-0000-0000-0000-0000000000f1'$q$,
  'Solo il Direttivo');

-- Password del Direttivo: 5 tentativi sbagliati ogni 15 minuti, poi blocco (anche con quella giusta).
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$
declare i int;
begin
  for i in 1..5 loop
    assert (select complete_registration('Ugo', 'Neri', 1990, 'NERI', null, array['milanac'], true, 'tentativo', array['capitano'], 'CC', 7, 'ps5', '{}'))
           = 'password_errata', 'tentativo sbagliato';
  end loop;
end $$;
select pg_temp.expect_error(
  $q$select complete_registration('Ugo', 'Neri', 1990, 'NERI', null, array['milanac'], true, 'prova-test', array['capitano'], 'CC', 7, 'ps5', '{}')$q$,
  'Troppi tentativi');
reset role;
do $$ begin
  assert (select count(*) from direttivo_password_attempts
          where user_id = '00000000-0000-0000-0000-0000000000f2') = 5, 'tentativi registrati';
end $$;
delete from direttivo_password_attempts;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$ begin
  assert (select complete_registration('Ugo', 'Neri', 1990, 'NERI', null, array['milanac'], true, 'prova-test', array['capitano'], 'CC', 7, 'ps5', '{}'))
         = 'ok', 'con la password giusta si completa';
end $$;
-- Chi è già nel club non ripassa dalla registrazione (squadre e ruolo li cambia il Direttivo).
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_error(
  $q$select complete_registration('Mario', 'Rossi', 1995, 'ROSSI', null, array['futuro'], false, null, null, 'ATT', 9, 'ps5', '{}')$q$,
  'già nel club');
-- Il primo Direttivo nominato dall'editor SQL prima di registrarsi completa la registrazione
-- (una volta sola) e resta Direttivo.
reset role;
select pg_temp.as_user(null);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a8', 'primo@example.com');
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000000a8';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a8');
do $$ begin
  assert (select complete_registration('Primo', 'Capo', 1985, 'CAPO', null, array['milanac'], false, null, null, 'CC', 8, 'ps5', '{}'))
         = 'ok', 'il primo Direttivo completa la registrazione';
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000a8') = 'direttivo',
    'e resta Direttivo';
end $$;
select pg_temp.expect_error(
  $q$select complete_registration('Primo', 'Capo', 1985, 'CAPO', null, array['futuro'], false, null, null, 'CC', 8, 'ps5', '{}')$q$,
  'già nel club');
-- Il permesso della registrazione vale per un solo aggiornamento del profilo:
-- il primo passa, il secondo nella stessa transazione no.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
select pg_temp.expect_error(
  $q$do $d$ begin
       perform set_config('milanac.registration', '1', true);
       update profiles set overall = 98 where id = '00000000-0000-0000-0000-0000000000f2';
       update profiles set overall = 99 where id = '00000000-0000-0000-0000-0000000000f2';
     end $d$$q$,
  'Solo il Direttivo');

-- Allegati: solo dalla propria cartella; i file della Sala Direttivo li legge solo chi vede il canale.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, image_path) select id, '00000000-0000-0000-0000-0000000000e2/foto.jpg' from channels where slug = 'main'$q$,
  'Allegato non valido');
reset role;
insert into storage.objects (bucket_id, name) values
  ('chat', '00000000-0000-0000-0000-00000000000d/segreto.jpg'),
  ('chat', '00000000-0000-0000-0000-0000000000e2/vocale.m4a');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into messages (channel_id, image_path)
  select id, '00000000-0000-0000-0000-00000000000d/segreto.jpg' from channels where slug = 'direttivo';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
insert into messages (channel_id, audio_path, duration_s)
  select id, '00000000-0000-0000-0000-0000000000e2/vocale.m4a', 12 from channels where slug = 'main';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (select count(*) from storage.objects
          where name = '00000000-0000-0000-0000-00000000000d/segreto.jpg') = 0,
    'il file della Sala Direttivo non si legge';
  assert (select count(*) from storage.objects
          where name = '00000000-0000-0000-0000-0000000000e2/vocale.m4a') = 1,
    'il vocale del canale generale sì';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from storage.objects
          where name = '00000000-0000-0000-0000-00000000000d/segreto.jpg') = 1,
    'il Direttivo legge i suoi allegati';
end $$;

-- Marcatori: il nome sulla carta vale più del gamertag copiato; un nome ambiguo non assegna gol.
reset role;
update profiles set display_name = 'VERDI', gamertag = null, teams = array['milanac'], active = true
  where id = '00000000-0000-0000-0000-0000000000e1';
update profiles set gamertag = 'verdi', teams = array['milanac'], active = true
  where id = '00000000-0000-0000-0000-0000000000e2';
do $$ begin
  assert (select count(*) from scorer_goals('Verdi 3', 'milanac')) = 1, 'un solo marcatore';
  assert (select player_id from scorer_goals('Verdi 3', 'milanac')) = '00000000-0000-0000-0000-0000000000e1',
    'conta il nome sulla carta';
  assert (select goals from scorer_goals('Verdi 3', 'milanac')) = 3, 'tre gol';
end $$;
update profiles set display_name = 'VERDI' where id = '00000000-0000-0000-0000-0000000000e2';
do $$ begin
  assert (select count(*) from scorer_goals('Verdi 3', 'milanac')) = 0, 'due carte uguali: nessun gol assegnato';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error($q$select * from scorer_goals('Verdi', 'milanac')$q$, 'permission denied');

-- Token del telefono: passa all'account che lo registra.
select register_device_token('token-condiviso', 'android');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select register_device_token('token-condiviso', 'android');
reset role;
do $$ begin
  assert (select user_id from device_tokens where token = 'token-condiviso') = '00000000-0000-0000-0000-0000000000e2',
    'il token segue l''account attuale';
  assert agora_uid_for('00000000-0000-0000-0000-00000000000d') = 1428967540, 'stesso numero Agora dell''app';
end $$;

-- Eliminazione dell'account: le foto vanno nella coda di pulizia.
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000000f2/foto.jpg');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
select delete_my_account();
reset role;
do $$ begin
  assert (select count(*) from profiles where id = '00000000-0000-0000-0000-0000000000f2') = 0, 'account eliminato';
  assert (select count(*) from storage_cleanup
          where bucket = 'avatars' and path = '00000000-0000-0000-0000-0000000000f2/foto.jpg') = 1,
    'foto in coda per la pulizia';
end $$;

-- ================================================================ affidabilità (0023)
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);
do $$ begin
  assert (select count(*) from pg_publication_tables where pubname = 'supabase_realtime'
          and tablename in ('matches', 'match_media', 'tournaments', 'tactics', 'channels')) = 5,
    'tempo reale per partite, foto e video, tornei, schemi e canali';
end $$;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a9', 'b@example.com');
update profiles set club_role = 'giocatore', display_name = 'GIALLI', teams = array['milanac'],
  field_position = 'ATT', active = true
  where id = '00000000-0000-0000-0000-0000000000a9';

-- Carte nero/oro: due giocatori si scambiano il reparto; un giocatore riceve una sola carta.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select assign_special_cards('00000000-0000-0000-0000-0000000000b3',
  '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "DIF"},
    {"player_id": "00000000-0000-0000-0000-0000000000e2", "reparto": "CEN"}]');
select assign_special_cards('00000000-0000-0000-0000-0000000000b3',
  '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "CEN"},
    {"player_id": "00000000-0000-0000-0000-0000000000e2", "reparto": "DIF"}]');
do $$ begin
  assert (select reparto from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and player_id = '00000000-0000-0000-0000-0000000000e1') = 'CEN', 'reparti scambiati (e1)';
  assert (select reparto from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and player_id = '00000000-0000-0000-0000-0000000000e2') = 'DIF', 'reparti scambiati (e2)';
end $$;
select pg_temp.expect_error(
  $q$select assign_special_cards('00000000-0000-0000-0000-0000000000b3',
    '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "DIF"},
      {"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "CEN"}]')$q$,
  'una sola carta');

-- Carte blu: una correzione dei marcatori che toglie la tripletta toglie anche la carta.
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, scorers)
values ('00000000-0000-0000-0000-0000000000b9', 'amichevole', 'Prova', now() + interval '5 days',
        'milanac', 4, 1, 'Gialli 3, Verdi');
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b9'
          and kind = 'blu' and player_id = '00000000-0000-0000-0000-0000000000a9') = 1, 'tripletta: carta blu';
end $$;
update matches set scorers = 'Gialli 2, Verdi 2' where id = '00000000-0000-0000-0000-0000000000b9';
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b9'
          and kind = 'blu') = 0, 'niente più tripletta: carta blu tolta';
end $$;
update matches set scorers = 'Gialli x3' where id = '00000000-0000-0000-0000-0000000000b9';
update matches set goals_for = null, goals_against = null where id = '00000000-0000-0000-0000-0000000000b9';
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b9') = 0,
    'risultato tolto: carta blu tolta';
end $$;

-- Giornata: due partite ufficiali alla stessa ora contano nell'ordine di inserimento.
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000c1', 'torneo', 'Alfa', date_trunc('day', now()) + interval '6 days 21 hours 30 minutes',
        'milanac', 2, 1);
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000c0', 'torneo', 'Beta', date_trunc('day', now()) + interval '6 days 21 hours 30 minutes',
        'milanac', 1, 1);
reset role;
do $$ begin
  assert match_number('00000000-0000-0000-0000-0000000000c1') + 1 = match_number('00000000-0000-0000-0000-0000000000c0'),
    'a parità di orario vale l''ordine di inserimento';
end $$;

-- Serie del portiere: correggere una partita ricontrolla le due successive.
update profiles set field_position = 'POR' where id = '00000000-0000-0000-0000-0000000000a9';
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, goalkeeper_id, created_at) values
  ('00000000-0000-0000-0000-0000000000d1', 'torneo', 'Uno', now() + interval '20 days', 'milanac', 1, 0, '00000000-0000-0000-0000-0000000000a9', now()),
  ('00000000-0000-0000-0000-0000000000d2', 'torneo', 'Due', now() + interval '21 days', 'milanac', 1, 0, '00000000-0000-0000-0000-0000000000a9', now()),
  ('00000000-0000-0000-0000-0000000000d3', 'torneo', 'Tre', now() + interval '22 days', 'milanac', 1, 0, '00000000-0000-0000-0000-0000000000a9', now());
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d3'
          and kind = 'blu' and player_id = '00000000-0000-0000-0000-0000000000a9') = 1, 'tre porte inviolate: carta blu';
end $$;
update matches set goals_against = 2 where id = '00000000-0000-0000-0000-0000000000d1';
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d3'
          and kind = 'blu') = 0, 'la prima partita ha subito gol: la carta della terza cade';
end $$;

-- Traguardi: le risposte per i giorni futuri non contano.
insert into attendance (player_id, date, status) values
  ('00000000-0000-0000-0000-0000000000a9', (now() at time zone 'Europe/Rome')::date + 1, 'presente'),
  ('00000000-0000-0000-0000-0000000000a9', (now() at time zone 'Europe/Rome')::date + 2, 'presente');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a9');
do $$ begin
  assert (player_stats('00000000-0000-0000-0000-0000000000a9')->>'presences')::int = 0,
    'le presenze future non contano';
end $$;

-- Formazione: salvata in un colpo solo, solo dal Direttivo.
select pg_temp.expect_error(
  $q$select save_formation(null, 'futuro', '4-4-2', '[]')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('test.formazione', save_formation(null, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-0000000000e2"},
    {"slot_index": 1, "x": 0.2, "y": 0.7, "label": "TS", "player_id": null}]')::text, false);
do $$ begin
  assert (select count(*) from formation_slots where formation_id = current_setting('test.formazione')::uuid) = 2,
    'posti salvati';
  assert save_formation(current_setting('test.formazione')::uuid, 'futuro', '3-5-2',
    '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": null}]') = current_setting('test.formazione')::uuid,
    'stessa formazione aggiornata';
  assert (select count(*) from formation_slots where formation_id = current_setting('test.formazione')::uuid) = 1,
    'i posti si sostituiscono';
  assert (select module from formations where id = current_setting('test.formazione')::uuid) = '3-5-2', 'modulo aggiornato';
end $$;
select pg_temp.expect_error(
  $q$select save_formation(null, 'futuro', '4-4-2', '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "non-un-id"}]')$q$,
  'uuid');

-- Stanza vocale: una stanza per volta; il segno di vita dice se si è ancora dentro.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select set_config('test.stanza_a', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.sessione_a', (select id from voice_sessions
  where room_id = current_setting('test.stanza_a')::uuid and left_at is null)::text, false);
select set_config('test.stanza_b', open_voice_room((select id from channels where slug = 'milanac'))::text, false);
do $$ begin
  assert current_setting('test.stanza_a') <> current_setting('test.stanza_b'), 'due stanze diverse';
  assert (select count(*) from voice_sessions
          where user_id = '00000000-0000-0000-0000-0000000000e1' and left_at is null) = 1,
    'entrando in un''altra stanza si esce dalla prima';
  assert (select closed_at is not null from voice_rooms where id = current_setting('test.stanza_a')::uuid),
    'la prima stanza, rimasta vuota, si chiude';
  assert voice_heartbeat(current_setting('test.sessione_a')::uuid) = false, 'sessione chiusa: il segno di vita lo dice';
end $$;
select leave_voice_room((select id from voice_sessions
  where user_id = '00000000-0000-0000-0000-0000000000e1' and left_at is null));
-- Finiti i 10.000 minuti gratuiti del mese non si entra più.
reset role;
insert into voice_sessions (room_id, user_id, joined_at, heartbeat_at, left_at)
select current_setting('test.stanza_a')::uuid, '00000000-0000-0000-0000-0000000000e2', t, t, t + interval '10000 minutes'
from (select (date_trunc('month', now() at time zone 'Europe/Rome') at time zone 'Europe/Rome') as t) x;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select open_voice_room((select id from channels where slug = 'main'))$q$, 'minuti gratuiti');
reset role;
delete from voice_sessions where left_at - joined_at = interval '10000 minutes';
do $$ begin
  assert (select count(*) from voice_rooms where closed_at is null) = 0, 'nessuna stanza aperta per errore';
end $$;

-- Chat: "letto fino a" con l'ora del server, mai nel futuro e mai all'indietro.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select mark_channel_read((select id from channels where slug = 'main'), now() + interval '1 day');
do $$ begin
  assert (select last_read_at from channel_reads where user_id = '00000000-0000-0000-0000-0000000000e1'
          and channel_id = (select id from channels where slug = 'main')) <= now(), 'mai oltre adesso';
end $$;
select mark_channel_read((select id from channels where slug = 'main'), now() - interval '1 day');
do $$ begin
  assert (select last_read_at from channel_reads where user_id = '00000000-0000-0000-0000-0000000000e1'
          and channel_id = (select id from channels where slug = 'main')) > now() - interval '1 hour',
    'mai all''indietro';
end $$;
select mark_channel_read((select id from channels where slug = 'direttivo'), now());
do $$ begin
  assert (select count(*) from channel_reads where user_id = '00000000-0000-0000-0000-0000000000e1'
          and channel_id = (select id from channels where slug = 'direttivo')) = 0,
    'niente "letto" sui canali che non si vedono';
end $$;
reset role;

-- ================================================================ preferenze notifiche (0024)
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update profiles set notify_prefs = '{"chat": false}' where id = '00000000-0000-0000-0000-0000000000e1';
do $$ begin
  assert (select notify_prefs->>'chat' from profiles where id = '00000000-0000-0000-0000-0000000000e1') = 'false',
    'ognuno sceglie le proprie notifiche';
end $$;
select pg_temp.expect_error(
  $q$update profiles set notify_prefs = '[]' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'notify_prefs');
-- Le preferenze degli altri non si toccano.
update profiles set notify_prefs = '{"chat": false}' where id = '00000000-0000-0000-0000-0000000000e2';
reset role;
do $$ begin
  assert (select notify_prefs from profiles where id = '00000000-0000-0000-0000-0000000000e2') = '{}'::jsonb,
    'preferenze altrui invariate';
end $$;

-- ================================================================ rifiniture (0025)
-- Partita eliminata: via le sue carte speciali e il loro annuncio; la serie del portiere si
-- ricontrolla sulle partite successive.
update matches set goals_against = 0 where id = '00000000-0000-0000-0000-0000000000d1';
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d3'
          and kind = 'blu' and player_id = '00000000-0000-0000-0000-0000000000a9') = 1,
    'di nuovo tre porte inviolate: torna la blu';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select assign_special_cards('00000000-0000-0000-0000-0000000000d2',
  '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "DIF"}]');
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d2') = 1,
    'carta nero/oro della partita';
  assert (select count(*) from messages where meta->>'type' = 'special_cards'
          and meta->>'match' = '00000000-0000-0000-0000-0000000000d2') = 1, 'annuncio della partita';
end $$;
delete from matches where id = '00000000-0000-0000-0000-0000000000d2';
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d2') = 0,
    'partita eliminata: via le sue carte';
  assert (select count(*) from messages where meta->>'type' = 'special_cards'
          and meta->>'match' = '00000000-0000-0000-0000-0000000000d2') = 0, 'e il loro annuncio';
end $$;
reset role;
do $$ begin
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000d3'
          and kind = 'blu') = 0, 'senza la partita eliminata la serie del portiere non c''è più';
  assert (select count(*) from special_cards where match_id is null) = 0, 'nessuna carta senza partita';
end $$;

-- La blu ha la precedenza anche quando arriva dopo: chi ha la nero/oro e poi fa tripletta
-- tiene solo la blu.
update matches set goals_for = 4, goals_against = 1, scorers = 'Gialli 2'
  where id = '00000000-0000-0000-0000-0000000000b9';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select assign_special_cards('00000000-0000-0000-0000-0000000000b9',
  '[{"player_id": "00000000-0000-0000-0000-0000000000a9"}]');
reset role;
do $$ begin
  assert (select kind from special_cards where match_id = '00000000-0000-0000-0000-0000000000b9'
          and player_id = '00000000-0000-0000-0000-0000000000a9') = 'nero_oro', 'prima la nero/oro';
end $$;
update matches set scorers = 'Gialli 3, Verdi' where id = '00000000-0000-0000-0000-0000000000b9';
do $$ begin
  assert (select string_agg(kind, ',') from special_cards where match_id = '00000000-0000-0000-0000-0000000000b9'
          and player_id = '00000000-0000-0000-0000-0000000000a9') = 'blu', 'poi la tripletta: resta solo la blu';
  assert (select body from messages where meta->>'type' = 'special_cards'
          and meta->>'match' = '00000000-0000-0000-0000-0000000000b9') like '%Blu elettrico: GIALLI%',
    'annuncio aggiornato con la blu';
end $$;

-- Carte nero/oro: chi cambia reparto tiene la sua carta (stesse date, nessun nuovo avviso).
reset role;
update special_cards set starts_at = now() - interval '2 days', ends_at = now() + interval '5 days'
  where match_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'nero_oro';
select set_config('test.carta_e1', (select id::text from special_cards
  where match_id = '00000000-0000-0000-0000-0000000000b3' and kind = 'nero_oro'
    and player_id = '00000000-0000-0000-0000-0000000000e1'), false);
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select assign_special_cards('00000000-0000-0000-0000-0000000000b3',
  '[{"player_id": "00000000-0000-0000-0000-0000000000e1", "reparto": "DIF"},
    {"player_id": "00000000-0000-0000-0000-0000000000e2", "reparto": "CEN", "bonus": 3}]');
reset role;
do $$ begin
  assert (select reparto from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and player_id = '00000000-0000-0000-0000-0000000000e1') = 'DIF', 'reparto cambiato';
  assert (select id::text from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and player_id = '00000000-0000-0000-0000-0000000000e1')
         = current_setting('test.carta_e1'), 'stessa carta (l''app non la festeggia di nuovo)';
  assert (select count(*) from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and starts_at < now() - interval '1 day') = 2, 'stesse date di prima';
  assert (select bonus from special_cards where match_id = '00000000-0000-0000-0000-0000000000b3'
          and kind = 'nero_oro' and player_id = '00000000-0000-0000-0000-0000000000e2') = 3, 'bonus corretto';
  assert (select count(*) from net.calls where body->>'kind' in ('special_card', 'special_cards_week')) = 0,
    'nessun nuovo avviso per un cambio di reparto o di bonus';
end $$;

-- Formazione: ora di pubblicazione dal server; il portiere viene dalla formazione pubblicata.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select save_formation(current_setting('test.formazione')::uuid, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-0000000000e2"},
    {"slot_index": 1, "x": 0.2, "y": 0.7, "label": "TS", "player_id": "00000000-0000-0000-0000-0000000000f1"},
    {"slot_index": 2, "x": 0.4, "y": 0.7, "label": "DC", "player_id": "00000000-0000-0000-0000-0000000000e1"}]');
update formations set published_at = '2001-01-01', published_module = '4-4-2',
  published_players = '{"0": "00000000-0000-0000-0000-0000000000e2", "1": "00000000-0000-0000-0000-0000000000f1",
                        "2": "00000000-0000-0000-0000-0000000000e1"}'
  where id = current_setting('test.formazione')::uuid;
reset role;
do $$ begin
  assert (select published_at from formations where id = current_setting('test.formazione')::uuid)
         > now() - interval '1 hour', 'ora di pubblicazione dal server, non dal telefono';
  assert (select body from messages where meta->>'type' = 'formation'
          and meta->>'id' = current_setting('test.formazione')
          order by created_at desc limit 1) like 'Formazione MILANAC FUTURO (4-4-2): POR VERDI, DC %',
    'annuncio con i soli giocatori attivi (f1 è uscito dal club)';
end $$;
-- La bozza cambia portiere senza pubblicare: il risultato prende quello pubblicato.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select save_formation(current_setting('test.formazione')::uuid, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-0000000000a9"}]');
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000d7', 'amichevole', 'Gatti', now(), 'futuro', 1, 0);
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000000d7')
         = '00000000-0000-0000-0000-0000000000e2', 'portiere della formazione pubblicata, non della bozza';
end $$;
-- Scegliere di nuovo "dalla formazione" (portiere vuoto) lo ricalcola.
update matches set goalkeeper_id = '00000000-0000-0000-0000-0000000000a9' where id = '00000000-0000-0000-0000-0000000000d7';
update matches set goalkeeper_id = null where id = '00000000-0000-0000-0000-0000000000d7';
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000000d7')
         = '00000000-0000-0000-0000-0000000000e2', 'portiere ricalcolato dalla formazione';
end $$;
-- Posto del portiere vuoto nella formazione pubblicata: nessun portiere (non quello della bozza).
update formations set published_at = now() + interval '1 second',
  published_players = '{"1": "00000000-0000-0000-0000-0000000000e1"}'
  where id = current_setting('test.formazione')::uuid;
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000d8', 'amichevole', 'Volpi', now(), 'futuro', 2, 0);
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000000d8') is null,
    'nessun portiere se nella formazione pubblicata il posto era vuoto';
end $$;

-- Classifica dei tornei e contatti social: solo il Direttivo, in una transazione.
reset role;
insert into tournaments (id, name, team) values ('00000000-0000-0000-0000-0000000000aa', 'Coppa di prova', 'milanac');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select save_standings('00000000-0000-0000-0000-0000000000aa', '[]')$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select save_club_links('[]')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select save_standings('00000000-0000-0000-0000-0000000000aa',
  '[{"team_name": " MILANAC ", "won": 3, "drawn": 1, "goals_for": 9, "goals_against": 2, "is_us": true},
    {"team_name": "Rivali", "lost": 2}]');
do $$ begin
  assert (select count(*) from tournament_standings where tournament_id = '00000000-0000-0000-0000-0000000000aa') = 2,
    'classifica salvata';
  assert (select won from tournament_standings where tournament_id = '00000000-0000-0000-0000-0000000000aa'
          and team_name = 'MILANAC' and is_us) = 3, 'righe complete';
end $$;
select save_standings('00000000-0000-0000-0000-0000000000aa', '[{"team_name": "Rivali", "won": 1}]');
select pg_temp.expect_error(
  $q$select save_standings('00000000-0000-0000-0000-0000000000aa', '[{"team_name": ""}]')$q$,
  'tournament_standings_team_name_check');
do $$ begin
  assert (select count(*) from tournament_standings where tournament_id = '00000000-0000-0000-0000-0000000000aa') = 1,
    'la classifica nuova sostituisce la vecchia; un errore non tocca niente';
end $$;
select save_club_links('[{"kind": "instagram", "url": "https://instagram.com/milanac"},
                         {"kind": "sito", "url": "https://milanac.example"}]');
select pg_temp.expect_error($q$select save_club_links('[{"kind": "sito", "url": "ftp://x"}]')$q$, 'Link non valido');
do $$ begin
  assert (select string_agg(kind || sort_order, ',' order by sort_order) from club_links) = 'instagram0,sito1',
    'contatti salvati nell''ordine; un errore non tocca niente';
end $$;
reset role;

-- Dati anagrafici: li vedono e li cambiano solo l'interessato e il Direttivo.
do $$ begin
  assert not exists (select 1 from information_schema.columns where table_schema = 'public'
                     and table_name = 'profiles' and column_name in ('first_name', 'last_name', 'birth_year', 'birth_date')),
    'nome, cognome e nascita non sono più in profiles';
  assert (select first_name || ' ' || last_name || ' ' || birth_year from profile_private
          where id = '00000000-0000-0000-0000-0000000000a1') = 'Mario Rossi 1995', 'la registrazione li salva a parte';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  assert (select count(*) from profile_private) = 1, 'un giocatore vede solo i propri';
end $$;
update profile_private set first_name = 'Marione' where id = '00000000-0000-0000-0000-0000000000a1';
update profile_private set first_name = 'Hacker' where id = '00000000-0000-0000-0000-0000000000a2';
select pg_temp.expect_error(
  $q$insert into profile_private (id, first_name) values ('00000000-0000-0000-0000-0000000000e1', 'Hacker')$q$,
  'row-level security');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from profile_private) >= 2, 'il Direttivo li vede tutti';
end $$;
insert into profile_private (id, first_name, last_name) values ('00000000-0000-0000-0000-0000000000e1', 'Enzo', 'Verdi');
reset role;
do $$ begin
  assert (select first_name from profile_private where id = '00000000-0000-0000-0000-0000000000a1') = 'Marione',
    'ognuno cambia i propri';
  assert (select first_name from profile_private where id = '00000000-0000-0000-0000-0000000000a2') = 'Fabio',
    'non quelli degli altri';
  assert (select first_name from profile_private where id = '00000000-0000-0000-0000-0000000000e1') = 'Enzo',
    'il Direttivo li completa';
  assert (select count(*) from pg_publication_tables where pubname = 'supabase_realtime'
          and tablename in ('tournament_standings', 'news', 'club_links', 'rules_versions', 'profile_private')) = 5,
    'tempo reale per classifiche, notizie, contatti, regolamento e dati anagrafici';
end $$;
set role anon;
select pg_temp.expect_error($q$select count(*) from profile_private$q$, 'permission denied');
reset role;

-- Nuovo ingresso: il Direttivo lo sa dalla Sala Direttivo; gli altri non vedono l'avviso.
do $$ begin
  assert (select body from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000000a1')
         like 'Nuovo ingresso: Rossi (Mario Rossi) · Giocatore · MILANAC · ATT · overall 60.%', 'avviso del nuovo ingresso';
  assert (select c.slug from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'new_member' and m.meta->>'member' = '00000000-0000-0000-0000-0000000000a1')
         = 'direttivo', 'nella Sala Direttivo';
end $$;
delete from net.calls;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000ab', 'nuovo@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ab');
select complete_registration('Nuovo', 'Arrivato', 2000, 'NUOVO', null, array['futuro'], false, null, null, 'DC', 5, 'ps5', '{}');
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select count(*) from messages where meta->>'type' = 'new_member') = 0,
    'un giocatore non vede gli avvisi della Sala Direttivo';
end $$;
reset role;
do $$ begin
  assert (select body from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000000ab')
         = 'Nuovo ingresso: NUOVO (Nuovo Arrivato) · Giocatore · MILANAC FUTURO · DC · overall 60. '
           'Controllate l''overall (si corregge dalla sua carta) e, se non lo conoscete, toglietelo dalla Rosa.',
    'avviso con nome, ruolo e squadra';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 1, 'e la notifica al Direttivo';
end $$;

-- Profili di chi non è ancora entrato (nome dell'account o della mail): solo lui e il Direttivo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (select count(*) from profiles where club_role = 'pending') = 0,
    'un giocatore non vede chi è ancora in attesa';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from profiles where club_role = 'pending') >= 1, 'il Direttivo sì';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
do $$ begin
  assert (select count(*) from profiles) = 1, 'chi è in attesa vede solo sé stesso';
end $$;
reset role;
select pg_temp.as_user(null);

-- Un portiere elimina l'account: lo storico delle sue partite non prende il portiere della
-- formazione di oggi, l'eliminazione riesce e non nascono carte.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000ac', 'portiere@example.com');
update profiles set club_role = 'giocatore', display_name = 'PORTIERE', teams = array['futuro'],
  field_position = 'POR' where id = '00000000-0000-0000-0000-0000000000ac';
update formations set published_at = now() + interval '1 minute',
  published_players = '{"0": "00000000-0000-0000-0000-0000000000e2"}'
  where id = current_setting('test.formazione')::uuid;
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, goalkeeper_id) values
  ('00000000-0000-0000-0000-0000000000f7', 'torneo', 'Lince', now() + interval '40 days', 'futuro', 1, 0,
   '00000000-0000-0000-0000-0000000000ac'),
  ('00000000-0000-0000-0000-0000000000f8', 'torneo', 'Tigre', now() + interval '41 days', 'futuro', 1, 0,
   '00000000-0000-0000-0000-0000000000ac');
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ac');
select delete_my_account();
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert not exists (select 1 from profiles where id = '00000000-0000-0000-0000-0000000000ac'), 'account eliminato';
  assert (select count(*) from matches where id in ('00000000-0000-0000-0000-0000000000f7',
          '00000000-0000-0000-0000-0000000000f8') and goalkeeper_id is null) = 2,
    'le sue partite restano senza portiere (non quello della formazione di oggi)';
  assert (select count(*) from net.calls where body->>'kind' = 'special_card') = 0, 'nessuna carta nuova';
end $$;
-- Il portiere della formazione pubblicata non c'è più: i risultati si salvano senza.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000ae', 'secondo@example.com');
update profiles set club_role = 'giocatore', display_name = 'SECONDO', teams = array['futuro']
  where id = '00000000-0000-0000-0000-0000000000ae';
update formations set published_at = now() + interval '2 minutes',
  published_players = '{"0": "00000000-0000-0000-0000-0000000000ae"}'
  where id = current_setting('test.formazione')::uuid;
delete from auth.users where id = '00000000-0000-0000-0000-0000000000ae';
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against)
values ('00000000-0000-0000-0000-0000000000f9', 'amichevole', 'Puma', now(), 'futuro', 2, 2);
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000000f9') is null,
    'risultato salvato senza portiere';
end $$;

-- ================================================================ poteri del Direttivo (0026)
-- Partenza: un solo Direttivo attivo (0d).
reset role;
select pg_temp.as_user(null);
update profiles set club_role = 'giocatore'
  where club_role = 'direttivo' and id <> '00000000-0000-0000-0000-00000000000d';
do $$ begin
  assert (select count(*) from profiles where club_role = 'direttivo' and active) = 1, 'un solo Direttivo';
end $$;
delete from messages where meta->>'type' = 'direttivo';

-- Promozione con le etichette: messaggio nella Sala Direttivo con chi l'ha decisa.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
-- Un giocatore non promuove nessuno (la riga degli altri non la può toccare) né sé stesso.
update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000000e2';
select pg_temp.expect_error(
  $q$update profiles set club_role = 'direttivo' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000e2') = 'giocatore',
    'un giocatore non promuove gli altri';
end $$;
update profiles set club_role = 'direttivo', direttivo_roles = array['presenze', 'capitano']
  where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000000e1') = 'direttivo',
    'promosso nel Direttivo';
  assert (select body from messages where meta->>'type' = 'direttivo'
          and meta->>'member' = '00000000-0000-0000-0000-0000000000e1')
         like '% è entrato nel Direttivo (Capitano, Resp. Presenze) · nominato da %.', 'avviso della promozione';
end $$;
-- Retrocessione: le etichette si azzerano e resta traccia.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select direttivo_roles from profiles where id = '00000000-0000-0000-0000-0000000000e1') = '{}',
    'etichette azzerate';
  assert (select count(*) from messages where meta->>'type' = 'direttivo'
          and body like '% non fa più parte del Direttivo · deciso da %') = 1, 'avviso della retrocessione';
end $$;

-- L'ultimo del Direttivo non si può retrocedere, rimuovere né eliminare da solo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-00000000000d'$q$,
  'almeno un membro del Direttivo');
select pg_temp.expect_error(
  $q$update profiles set active = false where id = '00000000-0000-0000-0000-00000000000d'$q$,
  'almeno un membro del Direttivo');
select pg_temp.expect_error($q$select delete_my_account()$q$, 'ultimo membro del Direttivo');
-- Con un altro Direttivo sì (tutti hanno gli stessi poteri, anche su sé stessi).
update profiles set club_role = 'direttivo', direttivo_roles = array['tornei']
  where id = '00000000-0000-0000-0000-0000000000e2';
update profiles set club_role = 'giocatore' where id = '00000000-0000-0000-0000-00000000000d';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
update profiles set club_role = 'direttivo', direttivo_roles = array['capitano']
  where id = '00000000-0000-0000-0000-00000000000d';
reset role;
do $$ begin
  assert (select count(*) from profiles where club_role = 'direttivo' and active) = 2, 'due Direttivo';
end $$;

-- Eliminazione dell'account di un altro membro: solo il Direttivo, non il proprio.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000ad', 'estraneo@example.com');
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-0000000000ad/foto.jpg');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select delete_member_account('00000000-0000-0000-0000-0000000000ad')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$select delete_member_account('00000000-0000-0000-0000-00000000000d')$q$, 'Impostazioni');
do $$ begin
  assert (select count(*) from profiles where id = '00000000-0000-0000-0000-0000000000ad'
          and club_role = 'pending') = 1, 'il Direttivo vede chi è registrato ma non è entrato';
end $$;
select delete_member_account('00000000-0000-0000-0000-0000000000ad');
reset role;
do $$ begin
  assert not exists (select 1 from auth.users where id = '00000000-0000-0000-0000-0000000000ad'), 'account eliminato';
  assert not exists (select 1 from profiles where id = '00000000-0000-0000-0000-0000000000ad'), 'profilo eliminato';
  assert (select count(*) from storage_cleanup
          where path = '00000000-0000-0000-0000-0000000000ad/foto.jpg') = 1, 'foto in coda per lo Storage';
  -- Chi l'ha deciso, non il nome di chi se n'è andato (0053).
  assert (select count(*) from messages where meta->>'type' = 'account_deleted'
          and body like '% ha eliminato un''iscrizione mai completata.') = 1
     and not exists (select 1 from messages where body like '%estraneo%'), 'traccia nella Sala Direttivo';
end $$;

-- Foto del profilo: il Direttivo può toglierla, un giocatore no.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a9');
delete from storage.objects where bucket_id = 'avatars' and name = '00000000-0000-0000-0000-0000000000e1/foto.jpg';
reset role;
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'avatars'
          and name = '00000000-0000-0000-0000-0000000000e1/foto.jpg') = 1, 'un giocatore non toglie la foto altrui';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
delete from storage.objects where bucket_id = 'avatars' and name = '00000000-0000-0000-0000-0000000000e1/foto.jpg';
update profiles set avatar_path = null where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'avatars'
          and name = '00000000-0000-0000-0000-0000000000e1/foto.jpg') = 0, 'il Direttivo toglie la foto';
  assert (select avatar_path from profiles where id = '00000000-0000-0000-0000-0000000000e1') is null,
    'e il riferimento nel profilo';
end $$;

-- Stanza vocale chiusa dal Direttivo per tutti.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select set_config('test.stanza_c', open_voice_room((select id from channels where slug = 'main'))::text, false);
select set_config('test.sessione_c', (select id from voice_sessions
  where room_id = current_setting('test.stanza_c')::uuid and left_at is null)::text, false);
select pg_temp.expect_error(
  $q$select close_voice_room(current_setting('test.stanza_c')::uuid)$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select close_voice_room(current_setting('test.stanza_c')::uuid);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert voice_heartbeat(current_setting('test.sessione_c')::uuid) = false,
    'il telefono di chi era dentro scopre che la stanza è chiusa';
end $$;
reset role;
do $$ begin
  assert (select closed_at is not null from voice_rooms where id = current_setting('test.stanza_c')::uuid),
    'stanza chiusa';
  assert (select count(*) from voice_sessions where room_id = current_setting('test.stanza_c')::uuid
          and left_at is null) = 0, 'nessuno resta dentro';
end $$;

-- ================================================================ diretta TV (0027)
-- I minuti dei gol: facoltativi, validi e mai più dei gol del risultato.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, scorers, timeline)
values ('00000000-0000-0000-0000-0000000000bd', 'amichevole', 'Diretta', now(), 'milanac', 2, 1, 'Rossi (2)',
        '[{"minute": 18, "side": "them"}, {"minute": 52, "side": "us", "scorer": "Rossi"}]');
select pg_temp.expect_error(format(
  $q$update matches set timeline = %L where id = '00000000-0000-0000-0000-0000000000bd'$q$, t),
  'matches_timeline_valid')
from unnest(array[
  '{}',                                                -- non è un elenco
  '[{"minute": 0, "side": "us"}]',                     -- minuto fuori misura
  '[{"minute": 131, "side": "us"}]',
  '[{"minute": 12.5, "side": "us"}]',                  -- minuto non intero
  '[{"minute": "12", "side": "us"}]',                  -- minuto scritto come testo
  '[{"minute": 12}]',                                  -- di chi è il gol?
  '[{"minute": 12, "side": "noi"}]',
  '[{"minute": 12, "side": "us", "scorer": 5}]',
  '[{"minute": 12, "side": "us", "scorer": "' || repeat('x', 61) || '"}]',
  '[{"minute": 1, "side": "us"}, {"minute": 2, "side": "us"}, {"minute": 3, "side": "us"}]',
  '[{"minute": 5, "side": "them"}, {"minute": 6, "side": "them"}]'
]) t;
-- Il risultato non scende sotto i gol con il minuto.
select pg_temp.expect_error(
  $q$update matches set goals_for = 0 where id = '00000000-0000-0000-0000-0000000000bd'$q$,
  'matches_timeline_valid');
update matches set timeline = '[{"minute": 18, "side": "them"}, {"minute": 52, "side": "us", "scorer": "Rossi"},
                                {"minute": 90, "side": "us", "scorer": null}]'
  where id = '00000000-0000-0000-0000-0000000000bd';
-- Un giocatore non li cambia.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update matches set timeline = '[]' where id = '00000000-0000-0000-0000-0000000000bd';
reset role;
do $$ begin
  assert (select jsonb_array_length(timeline) from matches
          where id = '00000000-0000-0000-0000-0000000000bd') = 3, 'minuti salvati dal Direttivo';
  assert not exists (select 1 from matches
                     where id <> '00000000-0000-0000-0000-0000000000bd' and timeline <> '[]'::jsonb),
    'le partite di prima restano senza minuti';
end $$;

-- ================================================================ archetipi e PlayStyle (0028)
-- Il giocatore sceglie i suoi PlayStyle (al massimo 6, di cui 2 "+", senza doppioni).
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update profiles set play_style = 'Finalizzatore',
                    play_styles = '{tiro_potente+,scatto,primo_controllo}'
  where id = '00000000-0000-0000-0000-0000000000e1';
select pg_temp.expect_error(format(
  $q$update profiles set play_styles = %L where id = '00000000-0000-0000-0000-0000000000e1'$q$, s),
  'profiles_play_styles_valid')
from unnest(array[
  '{a1,b2,c3,d4,e5,f6,g7}',                       -- più di 6 (e codici non validi)
  '{uno,due,tre,quattro,cinque,sei,sette}',       -- più di 6
  '{tiro_potente+,scatto+,rapido+}',              -- più di 2 "+"
  '{scatto,scatto+}',                             -- doppione
  '{Tiro}',                                       -- maiuscole
  '{tiro potente}',                               -- spazio
  '{x}'                                           -- troppo corto
]) s;
-- Gli altri non cambiano i PlayStyle di un compagno (la riga non è sua).
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a9');
update profiles set play_styles = '{}' where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select play_styles from profiles where id = '00000000-0000-0000-0000-0000000000e1')
         = '{tiro_potente+,scatto,primo_controllo}', 'PlayStyle salvati dal giocatore';
  assert (select count(*) from profiles where play_styles is null) = 0, 'mai null';
end $$;

-- ================================================================ Match Day (0029)
-- Il codice del party lo scrive il Direttivo; un giocatore no.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into events (id, type, title, starts_at)
values ('00000000-0000-0000-0000-0000000000c9', 'torneo', 'FVPA – 4ª giornata vs Lupi', now() + interval '3 hours');
update events set party_code = 'MILANAC21' where id = '00000000-0000-0000-0000-0000000000c9';
select pg_temp.expect_error(
  $q$update events set party_code = '   ' where id = '00000000-0000-0000-0000-0000000000c9'$q$,
  'events_party_code_len');
select pg_temp.expect_error(format(
  $q$update events set party_code = %L where id = '00000000-0000-0000-0000-0000000000c9'$q$,
  repeat('x', 41)), 'events_party_code_len');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update events set party_code = 'INTRUSO' where id = '00000000-0000-0000-0000-0000000000c9';
reset role;
do $$ begin
  assert (select party_code from events where id = '00000000-0000-0000-0000-0000000000c9') = 'MILANAC21',
    'il codice resta quello del Direttivo';
end $$;

-- ================================================================ sondaggi in chat (0030)
-- Tre giocatori: 5a1 e 5a2 nella squadra MILANAC, 5a3 solo nel Futuro.
reset role;
select pg_temp.as_user(null);
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000005a1', 'sondaggi1@example.com'),
  ('00000000-0000-0000-0000-0000000005a2', 'sondaggi2@example.com'),
  ('00000000-0000-0000-0000-0000000005a3', 'sondaggi3@example.com');
update profiles set club_role = 'giocatore', active = true, teams = array['milanac']
  where id in ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005a2');
update profiles set club_role = 'giocatore', active = true, teams = array['futuro']
  where id = '00000000-0000-0000-0000-0000000005a3';
do $$ begin
  assert valid_poll_meta('{"type": "poll", "options": ["Martedì", "Mercoledì"]}'), 'due opzioni';
  assert valid_poll_meta('{"type": "poll", "options": ["A", "B", "C"], "multiple": true}'), 'scelta multipla';
  assert not valid_poll_meta('{"type": "poll", "options": ["Solo una"]}'), 'una opzione non basta';
  assert not valid_poll_meta('{"type": "poll", "options": ["A", "a "]}'), 'opzioni uguali';
  assert not valid_poll_meta('{"type": "poll", "options": ["A", "  "]}'), 'opzione vuota';
  assert not valid_poll_meta('{"type": "poll", "options": ["A", 2]}'), 'opzione non testo';
  assert not valid_poll_meta('{"type": "poll", "options": "A,B"}'), 'opzioni non in elenco';
  assert not valid_poll_meta('{"type": "poll", "options": ["A", "B"], "multiple": "sì"}'), 'multiple non booleano';
  assert not valid_poll_meta(jsonb_build_object('type', 'poll', 'options',
    (select jsonb_agg(i::text) from generate_series(1, 11) i))), 'più di 10 opzioni';
  assert not valid_poll_meta(jsonb_build_object('type', 'poll', 'options',
    jsonb_build_array('A', repeat('x', 81)))), 'opzione oltre 80 caratteri';
end $$;

-- Il giocatore crea un sondaggio nel canale della sua squadra (anche "chiuso" nasce aperto).
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
insert into messages (id, channel_id, body, meta)
select '00000000-0000-0000-0000-0000000005b1', id, 'Quando giochiamo l''amichevole?',
       '{"type": "poll", "options": ["Martedì", "Mercoledì", "Giovedì"], "closed_at": "2026-01-01T00:00:00Z"}'
from channels where slug = 'milanac';
insert into messages (id, channel_id, body, meta)
select '00000000-0000-0000-0000-0000000005b2', id, 'Che cosa portiamo al torneo?',
       '{"type": "poll", "options": ["Maglie nuove", "Cuffie", "Pizza"], "multiple": true}'
from channels where slug = 'milanac';
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, meta) select id, 'Una sola?', '{"type": "poll", "options": ["Sì"]}' from channels where slug = 'milanac'$q$,
  'messages_poll_valid');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, meta) select id, '  ', '{"type": "poll", "options": ["Sì", "No"]}' from channels where slug = 'milanac'$q$,
  'violates check constraint');
select pg_temp.expect_error(format(
  $q$insert into messages (channel_id, body, meta) select id, %L, '{"type": "poll", "options": ["Sì", "No"]}' from channels where slug = 'milanac'$q$,
  repeat('x', 301)), 'messages_poll_valid');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, body, image_path, meta) select id, 'Con foto?', '00000000-0000-0000-0000-0000000005a1/x.jpg', '{"type": "poll", "options": ["Sì", "No"]}' from channels where slug = 'milanac'$q$,
  'messages_poll_valid');
do $$ begin
  assert not (select meta ? 'closed_at' from messages where id = '00000000-0000-0000-0000-0000000005b1'),
    'il sondaggio nasce aperto';
end $$;

-- Si vota (una opzione), si cambia idea, si ritira il voto; niente opzioni fuori elenco
-- o doppie dove se ne sceglie una sola.
select vote_poll('00000000-0000-0000-0000-0000000005b1', array[0]);
select vote_poll('00000000-0000-0000-0000-0000000005b1', array[1]);
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[0, 2])$q$, 'una sola opzione');
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[3])$q$, 'Opzione non valida');
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[-1])$q$, 'Opzione non valida');
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[null]::int[])$q$, 'Opzione non valida');
select vote_poll('00000000-0000-0000-0000-0000000005b2', array[2, 0, 2]);
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
select vote_poll('00000000-0000-0000-0000-0000000005b1', array[1]);
select vote_poll('00000000-0000-0000-0000-0000000005b2', array[0]);
select vote_poll('00000000-0000-0000-0000-0000000005b2', '{}');
-- Niente scritture dirette sui voti, nemmeno a nome proprio.
select pg_temp.expect_error(
  $q$insert into poll_votes (message_id, user_id, options) values ('00000000-0000-0000-0000-0000000005b1', '00000000-0000-0000-0000-0000000005a2', '{2}')$q$,
  'row-level security');
do $$ begin
  assert (select options from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b1'
          and user_id = '00000000-0000-0000-0000-0000000005a1') = '{1}', 'voto cambiato';
  assert (select count(*) from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b1'
          and 1 = any(options)) = 2, 'due voti per mercoledì';
  assert (select options from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b2'
          and user_id = '00000000-0000-0000-0000-0000000005a1') = '{0,2}', 'scelte multiple senza doppioni';
  assert (select options from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b2'
          and user_id = '00000000-0000-0000-0000-0000000005a2') = '{}', 'voto ritirato';
end $$;

-- Chi è solo nel Futuro non vede né vota il sondaggio della prima squadra.
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[0])$q$, 'Sondaggio non trovato');
select pg_temp.expect_error(
  $q$select close_poll('00000000-0000-0000-0000-0000000005b1')$q$, 'Sondaggio non trovato');
do $$ begin
  assert (select count(*) from poll_votes) = 0, 'i voti di un canale non visibile restano nascosti';
end $$;
-- Un messaggio normale non è un sondaggio.
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
insert into messages (id, channel_id, body)
select '00000000-0000-0000-0000-0000000005b3', id, 'Messaggio normale' from channels where slug = 'milanac';
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b3', array[0])$q$, 'Sondaggio non trovato');

-- Lo chiude chi l'ha creato (o il Direttivo), non un altro giocatore; chiuso, non si vota più.
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
select pg_temp.expect_error(
  $q$select close_poll('00000000-0000-0000-0000-0000000005b1')$q$, 'solo chi l''ha creato');
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
do $$ begin
  assert close_poll('00000000-0000-0000-0000-0000000005b1') ? 'closed_at', 'chiuso dall''autore';
end $$;
select pg_temp.expect_error(
  $q$select vote_poll('00000000-0000-0000-0000-0000000005b1', array[0])$q$, 'chiuso');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert close_poll('00000000-0000-0000-0000-0000000005b2') ? 'closed_at', 'chiuso dal Direttivo';
  assert (select count(*) from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b1') = 2,
    'il Direttivo vede i voti';
end $$;
-- Eliminato il sondaggio, spariscono anche i voti.
delete from messages where id = '00000000-0000-0000-0000-0000000005b1';
reset role;
do $$ begin
  assert (select count(*) from poll_votes where message_id = '00000000-0000-0000-0000-0000000005b1') = 0,
    'voti eliminati con il sondaggio';
end $$;

-- ================================================================ reazioni ai messaggi (0041)
-- Si reagisce con un'emoji (anche composta), non con del testo.
do $$ begin
  assert valid_reaction('👍'), 'pollice';
  assert valid_reaction('❤️'), 'cuore con il selettore';
  assert valid_reaction('⚽'), 'pallone';
  assert valid_reaction('🇮🇹'), 'bandiera';
  assert valid_reaction('👍🏽'), 'tono della pelle';
  assert valid_reaction('👨‍👩‍👧‍👦'), 'famiglia';
  assert not valid_reaction('ok'), 'lettere';
  assert not valid_reaction('👍 ok'), 'emoji e testo';
  assert not valid_reaction('12'), 'numeri';
  assert not valid_reaction('<b>'), 'markup';
  assert not valid_reaction(''), 'vuota';
  assert not valid_reaction(null), 'null';
  assert not valid_reaction('🏽'), 'solo il tono della pelle';
  assert not valid_reaction(repeat('👍', 13)), 'troppo lunga';
end $$;

-- Un messaggio nuovo nasce senza reazioni, anche se chi lo manda le scrive nel meta.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
insert into messages (id, channel_id, body, meta)
select '00000000-0000-0000-0000-0000000041b1', id, 'Stasera alle 21?',
       '{"reactions": {"00000000-0000-0000-0000-0000000005a2": "👍"}, "altro": 1}'
from channels where slug = 'milanac';
do $$ begin
  assert (select meta from messages where id = '00000000-0000-0000-0000-0000000041b1') = '{"altro": 1}',
    'le reazioni scritte da chi manda il messaggio non restano';
end $$;

-- Una reazione a testa: la seconda sostituisce la prima; ognuno la sua.
select react_message('00000000-0000-0000-0000-0000000041b1', '👍');
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
select react_message('00000000-0000-0000-0000-0000000041b1', '🔥');
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
do $$ begin
  assert react_message('00000000-0000-0000-0000-0000000041b1', ' ❤️ ')->'reactions'
         = '{"00000000-0000-0000-0000-0000000005a1": "❤️", "00000000-0000-0000-0000-0000000005a2": "🔥"}',
    'la reazione nuova prende il posto di quella di prima';
  assert (select meta->'altro' from messages where id = '00000000-0000-0000-0000-0000000041b1') = '1',
    'il resto del meta non si tocca';
end $$;
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041b1', 'ciao')$q$, 'Reazione non valida');
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041ff', '👍')$q$, 'Messaggio non trovato');
-- Dall'app il messaggio non si modifica: le reazioni altrui non si toccano.
update messages set meta = '{"reactions": {}}' where id = '00000000-0000-0000-0000-0000000041b1';
do $$ begin
  assert (select jsonb_object_keys(meta->'reactions') is not null from messages
          where id = '00000000-0000-0000-0000-0000000041b1' limit 1), 'modifica diretta ignorata';
end $$;
-- Si toglie (null o vuoto); tolta l'ultima, nel meta non resta la chiave.
select react_message('00000000-0000-0000-0000-0000000041b1', null);
do $$ begin
  assert (select meta->'reactions' from messages where id = '00000000-0000-0000-0000-0000000041b1')
         = '{"00000000-0000-0000-0000-0000000005a2": "🔥"}', 'tolta solo la propria';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
do $$ begin
  assert not (react_message('00000000-0000-0000-0000-0000000041b1', '') ? 'reactions'),
    'senza reazioni la chiave sparisce';
end $$;
-- Chi non vede il canale (un giocatore del Futuro in quello della MILANAC) non reagisce.
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041b1', '👍')$q$, 'Messaggio non trovato');
-- Un sondaggio resta un sondaggio valido anche con le reazioni.
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
do $$ begin
  assert valid_poll_meta(react_message('00000000-0000-0000-0000-0000000005b2', '👏')),
    'reazione a un sondaggio';
end $$;
-- In Comunicazioni scrive solo il Direttivo, ma tutti possono reagire.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into messages (id, channel_id, body)
select '00000000-0000-0000-0000-0000000041b2', id, 'Domani amichevole alle 22' from channels where slug = 'comunicazioni';
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
do $$ begin
  assert react_message('00000000-0000-0000-0000-0000000041b2', '⚽')->'reactions'
         = '{"00000000-0000-0000-0000-0000000005a3": "⚽"}', 'reazione in Comunicazioni';
end $$;
-- Ai messaggi automatici non si reagisce; chi non è nel club non reagisce a niente.
reset role;
insert into messages (id, channel_id, kind, body)
select '00000000-0000-0000-0000-0000000041b3', id, 'system', 'Formazione pubblicata' from channels where slug = 'comunicazioni';
set role authenticated;
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041b3', '👍')$q$, 'non si può reagire');
reset role;
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000041a1', 'attesa41@example.com', '{"provider": "google"}');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000041a1');
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041b2', '👍')$q$, 'Messaggio non trovato');
select pg_temp.as_user(null);
select pg_temp.expect_error(
  $q$select react_message('00000000-0000-0000-0000-0000000041b2', '👍')$q$, 'Messaggio non trovato');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
delete from messages where id in ('00000000-0000-0000-0000-0000000041b1', '00000000-0000-0000-0000-0000000041b2');
reset role;
delete from messages where id = '00000000-0000-0000-0000-0000000041b3';

-- ================================================================ promemoria partita (0031, 0034)
-- Partite di lunedì 2 novembre 2026 alle 21:30 (ora italiana): m1 in calendario da giorni,
-- m2 creata alle 21:00 (ha già avuto la sua notifica), un allenamento che non conta.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
insert into events (id, type, title, starts_at, team, created_at) values
  ('00000000-0000-0000-0000-0000000006e1', 'torneo', 'FVPA – 5ª giornata vs Lupi',
   '2026-11-02 21:30 Europe/Rome', 'milanac', '2026-10-28 12:00 Europe/Rome'),
  ('00000000-0000-0000-0000-0000000006e2', 'amichevole', 'Amichevole vs Orsi',
   '2026-11-02 21:30 Europe/Rome', 'futuro', '2026-11-02 21:00 Europe/Rome'),
  ('00000000-0000-0000-0000-0000000006e3', 'allenamento', 'Allenamento',
   '2026-11-02 21:30 Europe/Rome', null, '2026-10-28 12:00 Europe/Rome');
delete from net.calls;
create function pg_temp.reminders(p_when text) returns int language sql as $$
  select count(*)::int from net.calls
  where body->>'kind' = 'match_reminder' and body->>'when' = p_when
$$;
-- Un'ora prima non parte più nulla: i convocati vanno in party trenta minuti prima.
select set_config('milanac.now', '2026-11-02 20:31 Europe/Rome', false);
select match_reminders_tick();
select set_config('milanac.now', '2026-11-02 20:55 Europe/Rome', false);
select match_reminders_tick();
do $$ begin
  assert pg_temp.reminders('party') + pg_temp.reminders('lobby') = 0, 'più di mezz''ora prima: niente';
  assert pg_temp.reminders('ora') = 0, 'niente più avviso un''ora prima';
end $$;
select set_config('milanac.now', '2026-11-02 21:01 Europe/Rome', false);
select match_reminders_tick();
select match_reminders_tick();
do $$ begin
  assert pg_temp.reminders('party') = 1, 'trenta minuti prima, una volta sola e solo per m1';
  assert (select body->>'id' from net.calls where body->>'when' = 'party')
         = '00000000-0000-0000-0000-0000000006e1', 'l''avviso del party è di m1';
  assert pg_temp.reminders('lobby') = 0, 'la lobby non ancora';
end $$;
-- m3: in calendario da giorni ma il controllo di pg_cron non è girato fino a 9 minuti
-- prima: niente "tutti in party" in ritardo, solo la lobby.
insert into events (id, type, title, starts_at, team, created_at) values
  ('00000000-0000-0000-0000-0000000006e4', 'torneo', 'Coppa vs Falchi',
   '2026-11-02 21:30 Europe/Rome', 'milanac', '2026-10-20 12:00 Europe/Rome');
select set_config('milanac.now', '2026-11-02 21:21 Europe/Rome', false);
select match_reminders_tick();
select match_reminders_tick();
do $$ begin
  assert pg_temp.reminders('party') = 1, 'niente "tutti in party" a 9 minuti dall''inizio';
  assert pg_temp.reminders('lobby') = 3, 'lobby per le tre partite, una volta sola';
  assert not exists (select 1 from net.calls where body->>'id' = '00000000-0000-0000-0000-0000000006e3'
                     and body->>'kind' = 'match_reminder'), 'l''allenamento non ha promemoria';
end $$;
select set_config('milanac.now', '2026-11-02 21:45 Europe/Rome', false);
select match_reminders_tick();
do $$ begin
  assert pg_temp.reminders('party') + pg_temp.reminders('lobby') = 4, 'a partita iniziata niente di nuovo';
end $$;
-- La partita m3 si sposta a martedì: i promemoria ripartono per il nuovo orario.
update events set starts_at = '2026-11-03 21:30 Europe/Rome'
  where id = '00000000-0000-0000-0000-0000000006e4';
select set_config('milanac.now', '2026-11-03 21:01 Europe/Rome', false);
select match_reminders_tick();
select set_config('milanac.now', '2026-11-03 21:21 Europe/Rome', false);
select match_reminders_tick();
select match_reminders_tick();
do $$ begin
  assert pg_temp.reminders('party') = 2 and pg_temp.reminders('lobby') = 4,
    'partita spostata: di nuovo "tutti in party" e lobby, una volta sola';
  assert (select count(*) from event_reminders where kind not in ('party', 'lobby', 'chiamata')) = 0,
    'solo i tipi nuovi';
end $$;
select pg_temp.expect_error(
  $q$insert into event_reminders (event_id, kind, starts_at) values ('00000000-0000-0000-0000-0000000006e1', 'ora', now())$q$,
  'event_reminders_kind_check');

-- La chiamata in lobby: solo il Direttivo, solo per le partite e nelle ore della partita,
-- al massimo una ogni 3 minuti.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-0000000006e1')$q$, 'Solo il Direttivo');
do $$ begin
  assert (select count(*) from event_reminders) = 0, 'i promemoria non si leggono dall''app';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('milanac.now', '2026-11-02 21:25 Europe/Rome', false);
do $$ begin
  assert call_to_lobby('00000000-0000-0000-0000-0000000006e1') = '2026-11-02 21:25 Europe/Rome'::timestamptz,
    'chiamata alle 21:25';
end $$;
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-0000000006e1')$q$, 'chiamata da poco');
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-0000000006e3')$q$, 'Partita non trovata');
select set_config('milanac.now', '2026-11-02 21:29 Europe/Rome', false);
select call_to_lobby('00000000-0000-0000-0000-0000000006e1');
select set_config('milanac.now', '2026-11-02 18:00 Europe/Rome', false);
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-0000000006e2')$q$, 'nelle ore della partita');
reset role;
do $$ begin
  assert pg_temp.reminders('chiamata') = 2, 'due chiamate a quattro minuti di distanza';
  assert (select count(*) from event_reminders where kind = 'chiamata'
          and sent_by = '00000000-0000-0000-0000-00000000000d') = 2, 'si sa chi ha chiamato';
end $$;
-- Eliminata la partita, spariscono anche i suoi promemoria.
delete from events where id = '00000000-0000-0000-0000-0000000006e1';
do $$ begin
  assert (select count(*) from event_reminders
          where event_id = '00000000-0000-0000-0000-0000000006e1') = 0, 'promemoria eliminati';
end $$;
select set_config('milanac.now', '', false);

-- Carte FUT con la foto vera (0032): le statistiche le scrivono il giocatore e il Direttivo;
-- chi si sta ancora registrando carica la foto nella propria cartella.
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert valid_fut_stats('{}'), 'nessuna statistica';
  assert valid_fut_stats('{"pac": 88, "sho": 1, "div": 99}'), 'di movimento e da portiere insieme';
  assert not valid_fut_stats('{"pac": 0}'), 'da 1';
  assert not valid_fut_stats('{"pac": 100}'), 'fino a 99';
  assert not valid_fut_stats('{"pac": 80.5}'), 'solo interi';
  assert not valid_fut_stats('{"pac": "80"}'), 'solo numeri';
  assert not valid_fut_stats('{"vel": 80}'), 'solo le chiavi note';
  assert not valid_fut_stats('[80]'), 'un oggetto';
  assert not valid_fut_stats(null), 'mai null';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
update profiles set fut_stats = '{"pac": 91, "sho": 84, "pas": 77, "dri": 88, "def": 40, "phy": 72}'
  where id = '00000000-0000-0000-0000-0000000000e1';
select pg_temp.expect_error(
  $q$update profiles set fut_stats = '{"pac": 120}' where id = '00000000-0000-0000-0000-0000000000e1'$q$,
  'profiles_fut_stats_valid');
-- Quelle di un altro no (nessuna riga toccata).
update profiles set fut_stats = '{"pac": 99}' where id = '00000000-0000-0000-0000-0000000000e2';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set fut_stats = fut_stats || '{"div": 70}'
  where id = '00000000-0000-0000-0000-0000000000e1';
reset role;
do $$ begin
  assert (select fut_stats from profiles where id = '00000000-0000-0000-0000-0000000000e1')
    = '{"pac": 91, "sho": 84, "pas": 77, "dri": 88, "def": 40, "phy": 72, "div": 70}'::jsonb,
    'statistiche del giocatore e del Direttivo';
  assert (select fut_stats from profiles where id = '00000000-0000-0000-0000-0000000000e2') = '{}'::jsonb,
    'nessuno modifica le statistiche altrui';
end $$;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000fa', 'foto@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000fa');
insert into storage.objects (bucket_id, name)
  values ('avatars', '00000000-0000-0000-0000-0000000000fa/foto_1.jpg');
update profiles set avatar_path = '00000000-0000-0000-0000-0000000000fa/foto_1.jpg'
  where id = '00000000-0000-0000-0000-0000000000fa';
-- La registrazione dell'app nuova non manda più il volto; quella delle app vecchie lo
-- manda ancora, ma non si salva.
select complete_registration('Ivo', 'Neri', 1996, 'NERI', null, array['milanac'], false, null, null,
  'POR', 1, 'ps5', '{"skin": 2}');
reset role;
do $$ begin
  assert (select avatar_path from profiles where id = '00000000-0000-0000-0000-0000000000fa')
    = '00000000-0000-0000-0000-0000000000fa/foto_1.jpg', 'la foto resta dopo la registrazione';
  assert (select face from profiles where id = '00000000-0000-0000-0000-0000000000fa') is null,
    'nessun volto, nemmeno dalle app vecchie';
  assert (select count(*) from profiles where face is not null) = 0, 'nessun volto disegnato';
  assert (select registration_completed_at from profiles
          where id = '00000000-0000-0000-0000-0000000000fa') is not null, 'registrazione completa';
end $$;

-- ================================================================ palle inattive (0035)
-- Chi batte rigori, punizioni e angoli: un titolare per ruolo (anche lo stesso per più
-- ruoli), ogni ruolo facoltativo. Tre giocatori del Futuro: PIRLO (ATT), GATTUSO (ES),
-- DIDA (POR).
reset role;
select pg_temp.as_user(null);
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000035a01', 'battitori1@example.com'),
  ('00000000-0000-0000-0000-000000035a02', 'battitori2@example.com'),
  ('00000000-0000-0000-0000-000000035a03', 'battitori3@example.com');
update profiles set club_role = 'giocatore', active = true, teams = array['futuro'],
  display_name = case id when '00000000-0000-0000-0000-000000035a01' then 'PIRLO'
                         when '00000000-0000-0000-0000-000000035a02' then 'GATTUSO' else 'DIDA' end
  where id in ('00000000-0000-0000-0000-000000035a01', '00000000-0000-0000-0000-000000035a02',
               '00000000-0000-0000-0000-000000035a03');
do $$ begin
  assert valid_set_pieces('{}'), 'nessun battitore';
  assert valid_set_pieces('{"rigori": "00000000-0000-0000-0000-000000035a01",
                            "angoli_dx": "00000000-0000-0000-0000-000000035a01"}'), 'lo stesso su più ruoli';
  assert not valid_set_pieces('{"corner": "00000000-0000-0000-0000-000000035a01"}'), 'solo i ruoli noti';
  assert not valid_set_pieces('{"rigori": "PIRLO"}'), 'solo id';
  assert not valid_set_pieces('{"rigori": null}'), 'un ruolo libero non ha la chiave';
  assert not valid_set_pieces('{"rigori": ["00000000-0000-0000-0000-000000035a01"]}'), 'uno per ruolo';
  assert not valid_set_pieces('[]'), 'un oggetto';
  assert not valid_set_pieces(null), 'mai null';
end $$;

-- Solo il Direttivo li sceglie, e solo tra i titolari.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000035a01');
select pg_temp.expect_error(
  $q$select save_formation(null, 'futuro', '4-4-2', '[]', '{}')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('test.battitori', save_formation(null, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-000000035a03"},
    {"slot_index": 5, "x": 0.1, "y": 0.5, "label": "ES", "player_id": "00000000-0000-0000-0000-000000035a02"},
    {"slot_index": 9, "x": 0.3, "y": 0.2, "label": "ATT", "player_id": "00000000-0000-0000-0000-000000035a01"}]',
  '{"rigori": "00000000-0000-0000-0000-000000035a01", "punizioni": "00000000-0000-0000-0000-000000035a01",
    "angoli_sx": "00000000-0000-0000-0000-000000035a02", "angoli_dx": "00000000-0000-0000-0000-000000035a01"}')::text,
  false);
do $$ begin
  assert (select set_pieces from formations where id = current_setting('test.battitori')::uuid)
    = '{"rigori": "00000000-0000-0000-0000-000000035a01", "punizioni": "00000000-0000-0000-0000-000000035a01",
        "angoli_sx": "00000000-0000-0000-0000-000000035a02", "angoli_dx": "00000000-0000-0000-0000-000000035a01"}'::jsonb,
    'battitori salvati con la formazione';
  assert (select published_set_pieces from formations where id = current_setting('test.battitori')::uuid) is null,
    'ancora da pubblicare';
end $$;
-- Un battitore in panchina (o non valido) non si salva, e la formazione resta com'era.
select pg_temp.expect_error(
  $q$select save_formation(current_setting('test.battitori')::uuid, 'futuro', '4-4-2',
    '[{"slot_index": 9, "x": 0.3, "y": 0.2, "label": "ATT", "player_id": "00000000-0000-0000-0000-000000035a01"}]',
    '{"angoli_sx": "00000000-0000-0000-0000-000000035a02"}')$q$, 'tra i titolari');
select pg_temp.expect_error(
  $q$select save_formation(current_setting('test.battitori')::uuid, 'futuro', '4-4-2', '[]',
    '{"rigori": "PIRLO"}')$q$, 'Palle inattive non valide');
do $$ begin
  assert (select count(*) from formation_slots where formation_id = current_setting('test.battitori')::uuid) = 3,
    'salvataggio annullato per intero';
end $$;
-- Anche scrivendo direttamente in tabella (policy "scrittura direttivo").
select pg_temp.expect_error(
  $q$update formations set set_pieces = '{"rigori": "00000000-0000-0000-0000-00000000000d"}'
     where id = current_setting('test.battitori')::uuid$q$, 'tra i titolari');
select pg_temp.expect_error(
  $q$update formations set set_pieces = '{"rigori": 7}' where id = current_setting('test.battitori')::uuid$q$,
  'Palle inattive non valide');
select pg_temp.expect_error(
  $q$update formations set published_set_pieces = '["00000000-0000-0000-0000-000000035a01"]'
     where id = current_setting('test.battitori')::uuid$q$, 'Palle inattive non valide');
-- Un giocatore non li cambia (nessuna riga toccata), ma li legge.
select pg_temp.as_user('00000000-0000-0000-0000-000000035a02');
update formations set set_pieces = '{"rigori": "00000000-0000-0000-0000-000000035a02"}'
  where id = current_setting('test.battitori')::uuid;
do $$ begin
  assert (select set_pieces->>'rigori' from formations where id = current_setting('test.battitori')::uuid)
    = '00000000-0000-0000-0000-000000035a01', 'il giocatore legge i battitori e non li cambia';
end $$;

-- Un'app che non conosce i battitori (save_formation con 4 parametri) tiene quelli ancora in
-- campo: PIRLO esce, i suoi ruoli restano liberi.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select save_formation(current_setting('test.battitori')::uuid, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-000000035a03"},
    {"slot_index": 5, "x": 0.1, "y": 0.5, "label": "ES", "player_id": "00000000-0000-0000-0000-000000035a02"}]');
do $$ begin
  assert (select set_pieces from formations where id = current_setting('test.battitori')::uuid)
    = '{"angoli_sx": "00000000-0000-0000-0000-000000035a02"}'::jsonb, 'chi esce dal campo perde i suoi ruoli';
end $$;

-- Pubblicazione: i battitori "congelati" sono solo titolari pubblicati, e l'annuncio in
-- Comunicazioni li scrive su una riga.
select save_formation(current_setting('test.battitori')::uuid, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-000000035a03"},
    {"slot_index": 5, "x": 0.1, "y": 0.5, "label": "ES", "player_id": "00000000-0000-0000-0000-000000035a02"},
    {"slot_index": 9, "x": 0.3, "y": 0.2, "label": "ATT", "player_id": "00000000-0000-0000-0000-000000035a01"}]',
  '{"rigori": "00000000-0000-0000-0000-000000035a01", "punizioni": "00000000-0000-0000-0000-000000035a01",
    "angoli_sx": "00000000-0000-0000-0000-000000035a02", "angoli_dx": "00000000-0000-0000-0000-000000035a01"}');
update formations set published_at = now(), published_by = '00000000-0000-0000-0000-00000000000d',
  published_module = '4-4-2',
  published_players = '{"0": "00000000-0000-0000-0000-000000035a03", "5": "00000000-0000-0000-0000-000000035a02",
                        "9": "00000000-0000-0000-0000-000000035a01"}',
  published_set_pieces = '{"rigori": "00000000-0000-0000-0000-000000035a01",
                           "punizioni": "00000000-0000-0000-0000-000000035a01",
                           "angoli_sx": "00000000-0000-0000-0000-000000035a02",
                           "angoli_dx": "00000000-0000-0000-0000-000000035a01"}'
  where id = current_setting('test.battitori')::uuid;
reset role;
do $$ begin
  assert (select published_set_pieces->>'angoli_sx' from formations
          where id = current_setting('test.battitori')::uuid) = '00000000-0000-0000-0000-000000035a02',
    'battitori pubblicati';
  assert (select body from messages where meta->>'type' = 'formation'
          and meta->>'id' = current_setting('test.battitori') order by created_at desc limit 1)
    like 'Formazione MILANAC FUTURO (4-4-2): POR DIDA, ES GATTUSO, ATT PIRLO%'
         || E'\nPalle inattive: rigori PIRLO · punizioni PIRLO · angoli sx GATTUSO, dx PIRLO',
    'annuncio con la riga dei battitori';
end $$;
-- Un battitore che non è tra i titolari pubblicati non si pubblica (il suo ruolo resta libero).
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update formations set published_at = now() + interval '1 second',
  published_players = '{"0": "00000000-0000-0000-0000-000000035a03", "5": "00000000-0000-0000-0000-000000035a02"}',
  published_set_pieces = '{"rigori": "00000000-0000-0000-0000-000000035a01",
                           "angoli_sx": "00000000-0000-0000-0000-000000035a02"}'
  where id = current_setting('test.battitori')::uuid;
reset role;
do $$ begin
  assert (select published_set_pieces from formations where id = current_setting('test.battitori')::uuid)
    = '{"angoli_sx": "00000000-0000-0000-0000-000000035a02"}'::jsonb, 'solo i titolari pubblicati battono';
end $$;
-- Un'app che non conosce i battitori pubblica senza mandarli: valgono quelli della bozza.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update formations set set_pieces = '{"angoli_sx": "00000000-0000-0000-0000-000000035a02",
                                     "angoli_dx": "00000000-0000-0000-0000-000000035a02"}'
  where id = current_setting('test.battitori')::uuid;
update formations set published_at = now() + interval '2 seconds',
  published_players = '{"0": "00000000-0000-0000-0000-000000035a03", "5": "00000000-0000-0000-0000-000000035a02",
                        "9": "00000000-0000-0000-0000-000000035a01"}'
  where id = current_setting('test.battitori')::uuid;
reset role;
do $$ begin
  assert (select published_set_pieces from formations where id = current_setting('test.battitori')::uuid)
    = '{"angoli_sx": "00000000-0000-0000-0000-000000035a02", "angoli_dx": "00000000-0000-0000-0000-000000035a02"}'::jsonb,
    'battitori della bozza';
  assert (select body from messages where meta->>'type' = 'formation'
          and meta->>'id' = current_setting('test.battitori') order by created_at desc limit 1)
    like E'%\nPalle inattive: angoli GATTUSO', 'stesso battitore per i due angoli: una parola sola';
  -- Senza battitori nessuna riga; chi è uscito dal club non si scrive.
  assert set_pieces_line('{}') is null, 'nessun battitore, nessuna riga';
  assert set_pieces_line('{"angoli_dx": "00000000-0000-0000-0000-000000035a01"}')
    = 'Palle inattive: angoli dx PIRLO', 'solo angoli da destra';
end $$;
update profiles set active = false where id = '00000000-0000-0000-0000-000000035a01';
do $$ begin
  assert set_pieces_line('{"rigori": "00000000-0000-0000-0000-000000035a01",
                           "punizioni": "00000000-0000-0000-0000-000000035a02"}')
    = 'Palle inattive: punizioni GATTUSO', 'chi è uscito dal club non compare';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error($q$select set_pieces_line('{}')$q$, 'permission denied');
-- La formazione di prova non resta l'ultima pubblicata del Futuro.
reset role;
select pg_temp.as_user(null);
delete from formations where id = current_setting('test.battitori')::uuid;

-- ================================================================ regolamento (0034)
-- Serate dal lunedì al venerdì: sabato e domenica senza eventi niente promemoria né assenze;
-- con un evento (non una riunione) valgono per chi gioca nella squadra dell'evento.
-- Gennaio 2030: venerdì 4, sabato 5, domenica 6, sabato 12 e sabato 19.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
create function pg_temp.membri(p_team text) returns int language sql as $$
  select count(*)::int from profiles
  where active and club_role <> 'pending' and (p_team is null or p_team = any(teams))
$$;
create function pg_temp.avvisi(p_kind text, p_day text) returns int language sql as $$
  select coalesce(sum(jsonb_array_length(body->'users')), 0)::int from net.calls
  where body->>'kind' = p_kind and body->>'day' = p_day
$$;
do $$ begin
  assert extract(isodow from date '2030-01-04') = 5 and extract(isodow from date '2030-01-05') = 6
     and extract(isodow from date '2030-01-06') = 7, 'date delle prove';
  assert club_evening('2030-01-04', array['milanac']), 'venerdì: serata';
  assert not club_evening('2030-01-05', array['milanac', 'futuro']), 'sabato senza eventi: niente serata';
  assert pg_temp.membri(null) > pg_temp.membri('futuro') and pg_temp.membri('futuro') > 0,
    'ci sono giocatori solo del MILANAC e giocatori del Futuro';
end $$;
-- Sabato 5: c'è solo una riunione, che non chiede presenze.
insert into events (type, title, starts_at, created_at) values
  ('riunione', 'Riunione direttivo', '2030-01-05 21:30 Europe/Rome', '2030-01-01 12:00 Europe/Rome');
select set_config('milanac.now', '2030-01-05 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-01-05 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' like 'attendance%') = 0,
    'sabato senza eventi: niente promemoria né avvisi di assenza';
  assert (select count(*) from attendance where date = '2030-01-05') = 0, 'sabato: nessuna assenza automatica';
  assert (select count(*) from daily_jobs where day = '2030-01-05') = 0, 'il sabato vuoto non si segna';
end $$;
-- Domenica 6: una partita del Futuro in calendario da giorni.
insert into events (type, title, starts_at, team, created_at) values
  ('torneo', 'Coppa vs Lupi', '2030-01-06 21:30 Europe/Rome', 'futuro', '2030-01-01 12:00 Europe/Rome');
select set_config('milanac.now', '2030-01-06 18:05 Europe/Rome', false);
select attendance_tick();
select attendance_tick();
select set_config('milanac.now', '2030-01-06 18:31 Europe/Rome', false);
select attendance_tick();
select attendance_tick();
do $$ begin
  assert club_evening('2030-01-06', array['futuro']) and not club_evening('2030-01-06', array['milanac']),
    'domenica: serata solo per il Futuro';
  assert pg_temp.avvisi('attendance_reminder', '2030-01-06') = pg_temp.membri('futuro'),
    'promemoria della domenica a chi gioca nel Futuro, una volta sola';
  assert pg_temp.avvisi('attendance_auto_absent', '2030-01-06') = pg_temp.membri('futuro'),
    'assenze automatiche della domenica per il Futuro';
  assert (select count(*) from attendance a join profiles p on p.id = a.player_id
          where a.date = '2030-01-06' and not 'futuro' = any(p.teams)) = 0,
    'chi gioca solo nel MILANAC non risulta assente';
end $$;
-- Venerdì 4, senza eventi: l'allenamento c'è per tutti, come sempre.
select set_config('milanac.now', '2030-01-04 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-01-04 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.avvisi('attendance_reminder', '2030-01-04') = pg_temp.membri(null), 'venerdì: promemoria a tutti';
  assert (select count(*) from attendance where date = '2030-01-04' and auto) = pg_temp.membri(null),
    'venerdì: assenze automatiche per tutti';
end $$;
-- Sabato 12: un'amichevole messa in calendario dopo le 18:30 non fa assenze (nessuno ha
-- potuto rispondere).
select set_config('milanac.now', '2030-01-12 19:05 Europe/Rome', false);
insert into events (type, title, starts_at, created_at) values
  ('amichevole', 'Amichevole vs Orsi', '2030-01-12 22:00 Europe/Rome', '2030-01-12 19:00 Europe/Rome');
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-01-12') = 0, 'evento dopo la scadenza: niente assenze';
  assert (select count(*) from daily_jobs where day = '2030-01-12') = 0, 'e il giorno non si segna';
end $$;
-- Sabato 19: alle 18:05 non c'è niente; l'evento messo alle 18:10 fa partire il promemoria.
select set_config('milanac.now', '2030-01-19 18:05 Europe/Rome', false);
select attendance_tick();
insert into events (type, title, starts_at, created_at) values
  ('torneo', 'Torneo vs Falchi', '2030-01-19 21:30 Europe/Rome', '2030-01-19 18:10 Europe/Rome');
select set_config('milanac.now', '2030-01-19 18:11 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.avvisi('attendance_reminder', '2030-01-19') = pg_temp.membri(null),
    'evento del sabato messo prima della scadenza: promemoria a tutti';
end $$;
-- Un evento spostato conta da quando è stato spostato (scheduled_at), non da quando è stato
-- creato. Due partite in calendario da giorni per febbraio: il torneo spostato a sabato 26
-- alle 19:00, dopo la scadenza (niente assenze); l'amichevole spostata a domenica 27 alle
-- 17:00, prima della scadenza (una serata normale).
insert into events (id, type, title, starts_at, created_at) values
  ('00000000-0000-0000-0000-0000000034a1', 'torneo', 'Torneo vs Aquile',
   '2030-02-02 21:30 Europe/Rome', '2030-01-20 12:00 Europe/Rome'),
  ('00000000-0000-0000-0000-0000000034a2', 'amichevole', 'Amichevole vs Tori',
   '2030-02-03 21:30 Europe/Rome', '2030-01-20 12:00 Europe/Rome');
do $$ begin
  assert (select bool_and(scheduled_at = created_at) and count(*) = 2 from events
          where id in ('00000000-0000-0000-0000-0000000034a1', '00000000-0000-0000-0000-0000000034a2')),
    'alla creazione scheduled_at è created_at';
  assert (select count(*) from events where scheduled_at is null) = 0, 'scheduled_at sempre presente';
end $$;
-- Come dall'app (il Direttivo, che salva sempre anche starts_at): se l'inizio non cambia,
-- scheduled_at resta; e scritto a mano non cambia.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('milanac.now', '2030-01-25 10:00 Europe/Rome', false);
update events set title = 'Torneo vs Aquile Nere', starts_at = '2030-02-02 21:30 Europe/Rome'
  where id = '00000000-0000-0000-0000-0000000034a1';
update events set scheduled_at = '2030-01-01 00:00 Europe/Rome'
  where id = '00000000-0000-0000-0000-0000000034a1';
do $$ begin
  assert (select scheduled_at from events where id = '00000000-0000-0000-0000-0000000034a1')
         = '2030-01-20 12:00 Europe/Rome'::timestamptz, 'stesso inizio: scheduled_at non cambia';
end $$;
-- Sabato 26 alle 19:00 il torneo passa a stasera alle 22:00.
select set_config('milanac.now', '2030-01-26 19:00 Europe/Rome', false);
update events set title = 'Torneo vs Aquile Nere', starts_at = '2030-01-26 22:00 Europe/Rome'
  where id = '00000000-0000-0000-0000-0000000034a1';
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '2030-01-26 19:01 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select scheduled_at from events where id = '00000000-0000-0000-0000-0000000034a1')
         = '2030-01-26 19:00 Europe/Rome'::timestamptz, 'spostato: scheduled_at è l''ora dello spostamento';
  assert extract(isodow from date '2030-01-26') = 6, 'il 26 è sabato';
  assert club_evening('2030-01-26', array['milanac', 'futuro'])
     and not club_evening('2030-01-26', array['milanac', 'futuro'], attendance_deadline('2030-01-26')),
    'c''è la serata, ma l''evento è arrivato dopo la scadenza';
  assert (select count(*) from attendance where date = '2030-01-26') = 0,
    'evento spostato su oggi dopo la scadenza: niente assenze';
  assert (select count(*) from daily_jobs where day = '2030-01-26') = 0, 'e il giorno non si segna';
end $$;
-- Domenica 27 alle 17:00 l'amichevole passa a stasera: promemoria e assenze come sempre.
select set_config('milanac.now', '2030-01-27 17:00 Europe/Rome', false);
update events set starts_at = '2030-01-27 21:30 Europe/Rome'
  where id = '00000000-0000-0000-0000-0000000034a2';
select set_config('milanac.now', '2030-01-27 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-01-27 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select scheduled_at from events where id = '00000000-0000-0000-0000-0000000034a2')
         = '2030-01-27 17:00 Europe/Rome'::timestamptz, 'spostata alle 17:00';
  assert pg_temp.avvisi('attendance_reminder', '2030-01-27') = pg_temp.membri(null),
    'evento spostato prima della scadenza: promemoria a tutti';
  assert (select count(*) from attendance where date = '2030-01-27' and auto) = pg_temp.membri(null),
    'evento spostato prima della scadenza: assenze automatiche come sempre';
end $$;
select set_config('milanac.now', '', false);

-- Ultima chiamata delle 18:20 (0043): a chi non ha ancora risposto, una volta sola.
-- Lunedì 7 gennaio: promemoria alle 18:05, un giocatore risponde alle 18:10.
select set_config('milanac.now', '2030-01-07 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-01-07 18:10 Europe/Rome', false);
insert into attendance (player_id, date, status)
values ('00000000-0000-0000-0000-0000000000e2', '2030-01-07', 'presente');
select set_config('milanac.now', '2030-01-07 18:19 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.avvisi('attendance_last_call', '2030-01-07') = 0, 'prima delle 18:20 niente ultima chiamata';
end $$;
select set_config('milanac.now', '2030-01-07 18:21 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-01-07 18:25 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert extract(isodow from date '2030-01-07') = 1, 'il 7 è lunedì';
  assert pg_temp.avvisi('attendance_reminder', '2030-01-07') = pg_temp.membri(null), 'promemoria a tutti';
  assert pg_temp.avvisi('attendance_last_call', '2030-01-07') = pg_temp.membri(null)
           - (select count(*) from attendance a join profiles p on p.id = a.player_id
              where a.date = '2030-01-07' and p.active and p.club_role <> 'pending'),
    'ultima chiamata solo a chi non ha risposto';
  assert (select count(*) from net.calls where body->>'kind' = 'attendance_last_call'
          and body->>'day' = '2030-01-07') = 1, 'una sola ultima chiamata';
  assert not exists (select 1 from net.calls c, jsonb_array_elements_text(c.body->'users') u
                     where c.body->>'kind' = 'attendance_last_call' and c.body->>'day' = '2030-01-07'
                       and u = '00000000-0000-0000-0000-0000000000e2'), 'chi ha risposto non la riceve';
end $$;
-- Sabato 9 febbraio: evento messo alle 18:21, il promemoria parte subito; l'ultima chiamata
-- non lo segue a ruota.
insert into events (type, title, starts_at, created_at) values
  ('amichevole', 'Amichevole vs Gufi', '2030-02-09 21:30 Europe/Rome', '2030-02-09 18:21 Europe/Rome');
select set_config('milanac.now', '2030-02-09 18:21 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-02-09 18:25 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.avvisi('attendance_reminder', '2030-02-09') = pg_temp.membri(null), 'promemoria dell''evento tardivo';
  assert pg_temp.avvisi('attendance_last_call', '2030-02-09') = 0, 'nessuna ultima chiamata subito dopo il promemoria';
end $$;

-- Promemoria dei risultati (0043): lunedì e mercoledì alle 23:40, nella Sala Direttivo.
create function pg_temp.promemoria_risultati(p_day text) returns int language sql as $$
  select count(*)::int from messages where meta->>'type' = 'results_reminder' and meta->>'day' = p_day
$$;
-- Lunedì 14 senza partite in calendario né risultati: promemoria generico, una volta sola.
select set_config('milanac.now', '2030-01-14 23:39 Europe/Rome', false);
select results_reminder_tick();
do $$ begin
  assert pg_temp.promemoria_risultati('2030-01-14') = 0, 'prima delle 23:40 niente';
end $$;
select set_config('milanac.now', '2030-01-14 23:41 Europe/Rome', false);
select results_reminder_tick();
select results_reminder_tick();
do $$ begin
  assert pg_temp.promemoria_risultati('2030-01-14') = 1, 'un promemoria il lunedì';
  assert (select body from messages where meta->>'type' = 'results_reminder' and meta->>'day' = '2030-01-14')
         = 'Promemoria del lunedì: se stasera avete giocato, inserite il risultato da Partite, scheda Risultati, con «Nuova partita».',
    'testo del promemoria generico';
  assert (select channel_id from messages where meta->>'type' = 'results_reminder' and meta->>'day' = '2030-01-14')
         = (select id from channels where slug = 'direttivo'), 'nella Sala Direttivo';
  assert (select count(*) from net.calls c join messages m on m.id::text = c.body->>'id'
          where c.body->>'kind' = 'chat_message' and m.meta->>'day' = '2030-01-14'
            and m.meta->>'type' = 'results_reminder') = 1, 'con la notifica della chat al Direttivo';
end $$;
-- Martedì 15: nessun promemoria.
select set_config('milanac.now', '2030-01-15 23:45 Europe/Rome', false);
select results_reminder_tick();
-- Mercoledì 16: partite in calendario per tutte e due le squadre, risultato solo del MILANAC.
insert into events (type, title, starts_at, team, created_at) values
  ('torneo', 'FVPA vs Lupi', '2030-01-16 21:30 Europe/Rome', 'milanac', '2030-01-10 12:00 Europe/Rome'),
  ('torneo', 'FVPA vs Orsi', '2030-01-16 22:15 Europe/Rome', 'futuro', '2030-01-10 12:00 Europe/Rome');
insert into matches (kind, opponent, played_at, team, goals_for, goals_against)
values ('torneo', 'Lupi', '2030-01-16 21:30 Europe/Rome', 'milanac', 2, 0),
       ('torneo', 'Orsi', '2030-01-16 22:15 Europe/Rome', 'futuro', null, null);
select set_config('milanac.now', '2030-01-16 23:45 Europe/Rome', false);
select results_reminder_tick();
-- Lunedì 21: niente in calendario, ma il risultato c'è già.
insert into matches (kind, opponent, played_at, team, goals_for, goals_against)
values ('amichevole', 'Gufi', '2030-01-21 21:30 Europe/Rome', 'futuro', 1, 1);
select set_config('milanac.now', '2030-01-21 23:50 Europe/Rome', false);
select results_reminder_tick();
do $$ begin
  assert pg_temp.promemoria_risultati('2030-01-15') = 0, 'il martedì niente';
  assert pg_temp.promemoria_risultati('2030-01-16') = 1, 'il mercoledì sì';
  assert (select body from messages where meta->>'type' = 'results_reminder' and meta->>'day' = '2030-01-16')
         = 'Promemoria del mercoledì: manca il risultato di stasera di MILANAC FUTURO. Inseritelo da Partite, scheda Risultati, con «Nuova partita».',
    'solo la squadra senza risultato (la partita senza gol è ancora da giocare)';
  assert (select meta->'teams' from messages where meta->>'type' = 'results_reminder' and meta->>'day' = '2030-01-16')
         = '["futuro"]'::jsonb, 'squadre mancanti nel messaggio';
  assert pg_temp.promemoria_risultati('2030-01-21') = 0, 'risultato già inserito: niente promemoria';
  assert not has_function_privilege('authenticated', 'public.results_reminder_tick()', 'execute'),
    'il promemoria lo fa partire solo il server';
end $$;
select set_config('milanac.now', '', false);

-- Etichette del Direttivo come nell'organigramma; i nomi di prima si traducono.
do $$ begin
  assert direttivo_roles_normalized(array['reclutatore', 'gestore', 'organizzatore', 'capitano', 'capitano'])
         = array['capitano', 'reclutamento', 'tornei'], 'nomi di prima tradotti, in ordine e senza doppioni';
  assert direttivo_roles_normalized(array['gestore']) = '{}', 'Gestore sparisce';
  assert direttivo_role_label('vicecapitano') = 'Vice-capitano'
     and direttivo_role_label('comunicazione') = 'Resp. Comunicazioni e Marketing'
     and direttivo_role_label('it') = 'Resp. IT', 'etichette';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set direttivo_roles = array['organizzatore', 'gestore', 'it', 'presidente']
  where id = '00000000-0000-0000-0000-0000000000e2';
select pg_temp.expect_error(
  $q$update profiles set direttivo_roles = array['allenatore'] where id = '00000000-0000-0000-0000-0000000000e2'$q$,
  'profiles_direttivo_roles_check');
reset role;
do $$ begin
  assert (select direttivo_roles from profiles where id = '00000000-0000-0000-0000-0000000000e2')
         = array['presidente', 'tornei', 'it'], 'app vecchia: etichette tradotte al salvataggio';
  assert (select count(*) from profiles
          where not direttivo_roles <@ array['presidente', 'fondatore', 'capitano', 'vicecapitano',
                                             'comunicazione', 'tecnico', 'reclutamento', 'tornei',
                                             'presenze', 'it']) = 0, 'solo etichette nuove';
end $$;

-- ================================================================ password di iscrizione (0037)
-- Utenti: 37a1 con email (via libera), 37a2 social, 37a3 registrato prima della regola.
reset role;
select pg_temp.as_user(null);
delete from signup_password_attempts;
delete from signup_approvals;
-- Un account già registrato quando la regola non c'era (iscrizioni ancora aperte).
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000037a3', 'prima@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
select complete_registration('Pino', 'Prima', 1994, 'PRIMA', null, array['futuro'], false, null, null, 'DC', 4, 'ps5', null);
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert exists (select 1 from signup_passes where user_id = '00000000-0000-0000-0000-0000000037a3'),
    'registrazione riuscita: la password risulta data anche con le iscrizioni aperte';
end $$;

-- Si torna alla regola: senza password impostata le iscrizioni sono chiuse per tutti.
delete from app_config where key = 'signup_mode';
do $$ begin
  assert signup_status() = 'chiuse', 'chiuse';
  assert request_signup('nuovo@example.com', 'qualsiasi') = 'chiuse', 'nessun via libera a iscrizioni chiuse';
  assert (select count(*) from signup_approvals) = 0, 'nessun via libera scritto';
  assert (select count(*) from signup_password_attempts) = 0, 'a iscrizioni chiuse non si contano tentativi';
end $$;
select pg_temp.expect_error(
  $q$insert into auth.users (id, email, raw_app_meta_data) values ('00000000-0000-0000-0000-0000000037a1', 'nuovo@example.com', '{"provider": "email"}')$q$,
  'serve la password del club');
-- Gli account dei login social nascono (la password non può viaggiare con loro) ma restano fuori.
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000037a2', 'social@example.com', '{"provider": "google", "providers": ["google"]}');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a2');
do $$ begin
  assert my_signup_gate() = 'chiuse', 'registrazione: iscrizioni chiuse';
  assert complete_registration('Sara', 'Social', 1998, 'SOCIAL', null, array['milanac'], false, null, null, 'CC', 8, 'ps5', null, 'qualsiasi')
         = 'iscrizioni_chiuse', 'a iscrizioni chiuse la registrazione non si salva';
  assert (select registration_completed_at from profiles where id = auth.uid()) is null, 'niente salvato';
end $$;

-- La imposta il Direttivo: solo lui, da 8 a 72 caratteri, nel database resta solo l'hash.
select pg_temp.expect_error($q$select set_signup_password('club-prova-2026')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error($q$select set_signup_password('corta')$q$, 'da 8 a 72');
select set_signup_password('club-prova-2026');
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert signup_status() = 'password', 'con la password: iscrizioni con password';
  assert (select value like '$2a$12$%' and value <> 'club-prova-2026' from app_config
          where key = 'signup_password_hash'), 'solo l''hash';
end $$;

-- Chi non è nel club (anon): password sbagliata, poi giusta. Dell'email resta solo l'impronta.
set role anon;
do $$ begin
  assert signup_status() = 'password', 'lo stato si legge senza account';
  assert request_signup('nuovo@example.com', 'sbagliata') = 'password_errata', 'password sbagliata';
  assert request_signup('  Nuovo@Example.com ', 'club-prova-2026') = 'ok', 'password giusta: via libera';
end $$;
select pg_temp.expect_error($q$select request_signup('senza-chiocciola', 'club-prova-2026')$q$, 'email non valido');
select pg_temp.expect_error($q$select set_signup_password('club-prova-2026')$q$, 'permission denied');
select pg_temp.expect_error($q$select check_signup_password('club-prova-2026')$q$, 'permission denied');
select pg_temp.expect_error($q$select signup_password_ok('club-prova-2026')$q$, 'permission denied');
select pg_temp.expect_error($q$select my_signup_gate()$q$, 'permission denied');
reset role;
do $$ begin
  assert (select count(*) from signup_password_attempts) = 1, 'un tentativo sbagliato contato';
  assert (select count(*) from signup_approvals where email_hash ~ '^[0-9a-f]{64}$'
          and expires_at between now() + interval '29 minutes' and now() + interval '31 minutes') = 1,
    'via libera di 30 minuti, senza l''indirizzo in chiaro';
end $$;
-- Un'altra email non ha il via libera; quella giusta sì (maiuscole e spazi non contano).
select pg_temp.expect_error(
  $q$insert into auth.users (id, email, raw_app_meta_data) values ('00000000-0000-0000-0000-0000000037a4', 'altro@example.com', '{"provider": "email"}')$q$,
  'serve la password del club');
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000037a1', 'nuovo@example.com', '{"provider": "email", "providers": ["email"]}');
do $$ begin
  assert (select count(*) from signup_approvals) = 0, 'via libera consumato';
  assert exists (select 1 from signup_passes where user_id = '00000000-0000-0000-0000-0000000037a1'),
    'resta scritto che la password è stata data';
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000037a1') = 'pending',
    'profilo creato in attesa, come sempre';
end $$;
-- Il via libera vale una volta e scade.
select pg_temp.expect_error(
  $q$insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000037a5', 'nuovo@example.com')$q$,
  'serve la password del club');
insert into signup_approvals (email_hash, expires_at)
values (signup_email_hash('scaduto@example.com'), now() - interval '1 minute');
select pg_temp.expect_error(
  $q$insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000037a5', 'scaduto@example.com')$q$,
  'serve la password del club');

-- Registrazione: chi ha già dato la password non la riscrive (nemmeno con l'app di prima).
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a1');
do $$ begin
  assert my_signup_gate() = 'ok', 'password già data creando l''account';
  assert complete_registration('Nino', 'Nuovo', 2001, 'NUOVO', null, array['milanac'], false, null, null, 'ATT', 11, 'ps5', null)
         = 'ok', 'registrazione senza riscriverla';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'giocatore', 'entrato nel club';
  assert my_signup_gate() = 'ok', 'chi è nel club non ripassa';
end $$;

-- Login social: la password si scrive in registrazione. Sbagliata non salva, giusta sì.
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a2');
do $$ begin
  assert my_signup_gate() = 'password', 'serve la password del club';
  assert complete_registration('Sara', 'Social', 1998, 'SOCIAL', null, array['milanac'], false, null, null, 'CC', 8, 'ps5', null, 'sbagliata')
         = 'password_club_errata', 'password del club sbagliata';
  assert (select registration_completed_at from profiles where id = auth.uid()) is null, 'niente salvato';
end $$;
select pg_temp.expect_error(
  $q$select complete_registration('Sara', 'Social', 1998, 'SOCIAL', null, array['milanac'], false, null, null, 'CC', 8, 'ps5', null)$q$,
  'aggiorna l''app');
select pg_temp.expect_error($q$select accept_rules((select max(number) from rules_versions))$q$, 'Completa prima');
do $$ begin
  assert complete_registration('Sara', 'Social', 1998, 'SOCIAL', null, array['milanac'], false, null, null, 'CC', 8, 'ps5', null, 'club-prova-2026')
         = 'ok', 'password del club giusta';
  assert my_signup_gate() = 'ok', 'password data';
end $$;
-- Le tabelle della regola non si leggono dalle app.
do $$ begin
  assert (select count(*) from signup_passes) = 0 and (select count(*) from signup_approvals) = 0
     and (select count(*) from signup_password_attempts) = 0, 'solo il server le legge';
end $$;
reset role;
do $$ begin
  assert (select count(*) from signup_password_attempts where origin = 'u:00000000-0000-0000-0000-0000000037a2') = 1,
    'il tentativo sbagliato resta contato sull''account';
  assert exists (select 1 from signup_passes where user_id = '00000000-0000-0000-0000-0000000037a2'), 'lasciapassare scritto';
end $$;

-- Seconda chiusura: chi ha la registrazione compilata ma non ha mai dato la password non
-- esce dall'attesa da solo; il Direttivo e l'editor SQL sì.
delete from signup_passes where user_id = '00000000-0000-0000-0000-0000000037a3';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
select pg_temp.expect_error($q$select accept_rules((select max(number) from rules_versions))$q$, 'serve la password di iscrizione');
do $$ begin
  assert my_signup_gate() = 'password', 'deve scriverla in registrazione';
  assert complete_registration('Pino', 'Prima', 1994, 'PRIMA', null, array['futuro'], false, null, null, 'DC', 4, 'ps5', null, 'club-prova-2026')
         = 'ok', 'la scrive e passa';
end $$;
select accept_rules((select max(number) from rules_versions));
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000037a3') = 'giocatore', 'entrato';
end $$;

-- Troppi tentativi: 5 errori in 15 minuti dalla stessa provenienza, poi si aspetta.
delete from signup_password_attempts;
set role anon;
do $$ begin
  for i in 1..5 loop
    assert request_signup('prova@example.com', 'tentativo ' || i) = 'password_errata', 'tentativo sbagliato';
  end loop;
end $$;
select pg_temp.expect_error($q$select request_signup('prova@example.com', 'club-prova-2026')$q$, 'Troppi tentativi');
reset role;
-- Password nuova: i tentativi di prima non contano più, la vecchia non vale.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_signup_password('nuova-club-2027');
reset role;
select pg_temp.as_user(null);
set role anon;
do $$ begin
  assert request_signup('prova@example.com', 'club-prova-2026') = 'password_errata', 'la vecchia non vale più';
  assert request_signup('prova@example.com', 'nuova-club-2027') = 'ok', 'la nuova sì';
end $$;
reset role;
-- Il Direttivo chiude le iscrizioni togliendo la password.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_signup_password('');
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert signup_status() = 'chiuse', 'iscrizioni chiuse dal Direttivo';
  assert not has_function_privilege('authenticated', 'public.signup_mode()', 'execute')
     and not has_function_privilege('authenticated', 'public.signup_origin()', 'execute')
     and not has_function_privilege('authenticated', 'public.signup_email_hash(text)', 'execute')
     and not has_function_privilege('anon', 'public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text, text)', 'execute'),
    'funzioni interne non chiamabili dalle app';
end $$;

-- ================================================================ foto ritagliate (0038)
-- 37a3 è un giocatore registrato: carica una foto, il server gli prepara il ritaglio.
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'public.cutout_failures'::regclass),
    'cutout_failures: RLS attiva';
  assert not exists (select 1 from pg_policies where tablename = 'cutout_failures'),
    'cutout_failures: nessuna policy, solo il server';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
update profiles set avatar_path = auth.uid()::text || '/foto_1.jpg' where id = auth.uid();
-- Un membro non può scrivere il ritaglio da sé (né leggere gli errori del server).
update profiles set avatar_cutout_path = auth.uid()::text || '/finto.webp' where id = auth.uid();
do $$ begin
  assert (select avatar_cutout_path from profiles where id = auth.uid()) is null,
    'il ritaglio non si imposta dall''app';
  assert (select count(*) from cutout_failures) = 0, 'gli errori non si leggono dall''app';
end $$;
select pg_temp.expect_error(
  $q$insert into cutout_failures (avatar_path) values ('x/foto_1.jpg')$q$, 'row-level security');
-- Il server (nessun utente collegato): prima un errore, poi il ritaglio riuscito.
reset role;
select pg_temp.as_user(null);
insert into cutout_failures (avatar_path, reason)
  values ('00000000-0000-0000-0000-0000000037a3/foto_1.jpg', 'prova');
select pg_temp.expect_error(
  $q$update profiles set avatar_cutout_path = 'altro/ritaglio_1.webp'
     where id = '00000000-0000-0000-0000-0000000037a3'$q$, 'profiles_avatar_cutout_path_check');
update profiles set avatar_cutout_path = id::text || '/ritaglio_1.webp'
  where id = '00000000-0000-0000-0000-0000000037a3' and avatar_path = id::text || '/foto_1.jpg';
do $$ begin
  assert (select avatar_cutout_path from profiles where id = '00000000-0000-0000-0000-0000000037a3')
         = '00000000-0000-0000-0000-0000000037a3/ritaglio_1.webp', 'il server scrive il ritaglio';
end $$;
-- Un'altra modifica al profilo non lo tocca; la foto nuova lo azzera e dimentica l'errore.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
update profiles set city = 'Milano' where id = auth.uid();
do $$ begin
  assert (select avatar_cutout_path from profiles where id = auth.uid()) is not null,
    'il ritaglio resta con le altre modifiche';
end $$;
update profiles set avatar_path = auth.uid()::text || '/foto_2.jpg' where id = auth.uid();
do $$ begin
  assert (select avatar_cutout_path from profiles where id = auth.uid()) is null,
    'foto nuova: ritaglio azzerato';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from cutout_failures) = 0, 'foto nuova: errore della vecchia dimenticato';
end $$;
-- Tolta la foto, via anche il ritaglio.
update profiles set avatar_cutout_path = id::text || '/ritaglio_2.webp'
  where id = '00000000-0000-0000-0000-0000000037a3';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
update profiles set avatar_path = null where id = auth.uid();
do $$ begin
  assert (select avatar_cutout_path from profiles where id = auth.uid()) is null,
    'foto tolta: ritaglio azzerato';
end $$;
reset role;
select pg_temp.as_user(null);

-- ================================================================ notifiche nel browser (0039)
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'public.web_push_subscriptions'::regclass),
    'web_push_subscriptions: RLS attiva';
  assert not has_function_privilege('anon', 'public.register_web_push(text, text, text)', 'execute')
     and not has_function_privilege('anon', 'public.web_push_public_key()', 'execute'),
    'niente notifiche senza account';
end $$;
-- Finché il workflow non ha generato le chiavi non c'è niente a cui iscriversi.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert web_push_public_key() is null, 'chiave non ancora generata';
end $$;
reset role;
select pg_temp.as_user(null);
insert into app_config (key, value) values ('vapid_public_key', 'CHIAVE-PUBBLICA-DI-PROVA')
  on conflict (key) do update set value = excluded.value;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert web_push_public_key() = 'CHIAVE-PUBBLICA-DI-PROVA', 'la chiave pubblica si legge';
  -- Il resto della configurazione no.
  assert (select count(*) from app_config) = 0, 'app_config resta chiusa';
end $$;
-- Si iscrive un browser; gli indirizzi che non sono di un servizio push si rifiutano.
select register_web_push(
  'https://fcm.googleapis.com/fcm/send/browser-1',
  'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
  'BTBZMqHH6r4Tts7J_aSIgg');
select pg_temp.expect_error(
  $q$select register_web_push('https://example.com/push', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'non valida');
select pg_temp.expect_error(
  $q$select register_web_push('https://fcm.googleapis.com.example.com/x', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'non valida');
select pg_temp.expect_error(
  $q$select register_web_push('http://fcm.googleapis.com/fcm/send/x', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'non valida');
select pg_temp.expect_error(
  $q$select register_web_push('https://fcm.googleapis.com/fcm/send/x', 'corta', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'non valida');
-- Non si scrive direttamente nella tabella (nemmeno a proprio nome).
select pg_temp.expect_error(
  $q$insert into web_push_subscriptions (endpoint, user_id, p256dh, auth) values
     ('https://fcm.googleapis.com/fcm/send/diretto', auth.uid(),
      'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'row-level security');
do $$ begin
  assert (select count(*) from web_push_subscriptions) = 1, 'la propria iscrizione si vede';
end $$;
-- Un altro membro non vede le iscrizioni altrui; se entra dallo stesso browser, passa a lui.
select pg_temp.as_user('00000000-0000-0000-0000-0000000037a3');
do $$ begin
  assert (select count(*) from web_push_subscriptions) = 0, 'le iscrizioni altrui non si vedono';
end $$;
select register_web_push(
  'https://fcm.googleapis.com/fcm/send/browser-1',
  'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
  'BTBZMqHH6r4Tts7J_aSIgg');
do $$ begin
  assert (select count(*) from web_push_subscriptions) = 1, 'il browser ora è dell''account entrato';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (select count(*) from web_push_subscriptions) = 0, 'a chi è uscito non arriva più niente';
end $$;
-- Al massimo 10 browser a testa: l'undicesimo fa uscire il più vecchio.
do $$ begin
  for i in 1..11 loop
    perform register_web_push(
      'https://updates.push.services.mozilla.com/wpush/v2/b' || i,
      'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
      'BTBZMqHH6r4Tts7J_aSIgg');
  end loop;
  assert (select count(*) from web_push_subscriptions) = 10, 'al massimo 10 browser';
end $$;
-- Si toglie la propria iscrizione (disattivando le notifiche o uscendo dall'account).
delete from web_push_subscriptions where endpoint = 'https://updates.push.services.mozilla.com/wpush/v2/b11';
do $$ begin
  assert (select count(*) from web_push_subscriptions) = 9, 'iscrizione tolta';
end $$;
-- Chi non è ancora nel club non si iscrive.
reset role;
select pg_temp.as_user(null);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000039a1', 'attesa39@example.com', '{"provider": "google"}');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000039a1');
select pg_temp.expect_error(
  $q$select register_web_push('https://fcm.googleapis.com/fcm/send/attesa', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
  'membri del club');
reset role;
select pg_temp.as_user(null);
delete from app_config where key = 'vapid_public_key';

-- ================================================================ registrazione con overall (0042)
-- Chi entra dichiara overall e stile di gioco alla registrazione; da membro l'overall lo
-- cambia solo il Direttivo. 42a1 usa l'app di prima (non manda i parametri nuovi), 42a2 la nuova.
reset role;
select pg_temp.as_user(null);
insert into app_config (key, value) values ('signup_mode', 'aperte');
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000042a1', 'vecchia42@example.com'),
  ('00000000-0000-0000-0000-0000000042a2', 'nuova42@example.com');
delete from net.calls;
set role authenticated;
-- App di prima: 13 o 14 parametri, come sempre. Overall 60, nessuno stile.
select pg_temp.as_user('00000000-0000-0000-0000-0000000042a1');
do $$ begin
  assert complete_registration('Olga', 'Vecchia', 1997, 'VECCHIA', null, array['milanac'], false, null, null, 'CC', 6, 'ps5', null)
         = 'ok', 'app di prima: la registrazione riesce senza i parametri nuovi';
  assert (select overall from profiles where id = auth.uid()) = 60, 'app di prima: overall 60';
  assert (select play_style from profiles where id = auth.uid()) is null, 'app di prima: nessuno stile';
  assert complete_registration('Olga', 'Vecchia', 1997, 'VECCHIA', null, array['milanac'], false, null, null, 'CC', 6, 'ps5', null, 'qualsiasi')
         = 'ok', 'app di prima con la password del club: come prima';
  assert (select overall from profiles where id = auth.uid()) = 60, 'resta 60';
end $$;
-- App nuova: overall fuori dall'intervallo della carta (40-99) e stile troppo lungo rifiutati.
select pg_temp.as_user('00000000-0000-0000-0000-0000000042a2');
select pg_temp.expect_error(
  $q$select complete_registration('Nina', 'Nuova', 2002, 'NUOVA', null, array['milanac'], false, null, null, 'ATT', 9, 'pc', null, null, 39, null)$q$,
  'Overall non valido');
select pg_temp.expect_error(
  $q$select complete_registration('Nina', 'Nuova', 2002, 'NUOVA', null, array['milanac'], false, null, null, 'ATT', 9, 'pc', null, null, 100, null)$q$,
  'Overall non valido');
select pg_temp.expect_error(
  $q$select complete_registration('Nina', 'Nuova', 2002, 'NUOVA', null, array['milanac'], false, null, null, 'ATT', 9, 'pc', null, null, 84, 'Uno stile di gioco troppo lungo')$q$,
  'Stile di gioco troppo lungo');
do $$ begin
  assert (select registration_completed_at from profiles where id = auth.uid()) is null,
    'con un overall non valido la registrazione non si salva';
  -- Valido: salvato con lo stile (senza spazi attorno). I parametri hanno il nome, come dall'app.
  assert complete_registration(
           p_first_name => 'Nina', p_last_name => 'Nuova', p_birth_year => 2002, p_display_name => 'NUOVA',
           p_motto => null, p_teams => array['milanac'], p_direttivo => false, p_direttivo_password => null,
           p_direttivo_roles => '{}', p_field_position => 'ATT', p_shirt_number => 9, p_platform => 'pc',
           p_face => null, p_club_password => '', p_overall => 84, p_play_style => ' Finalizzatore ')
         = 'ok', 'app nuova: overall e stile accettati';
  assert (select overall from profiles where id = auth.uid()) = 84, 'overall dichiarato salvato';
  assert (select play_style from profiles where id = auth.uid()) = 'Finalizzatore', 'stile di gioco salvato';
  -- Finché non è nel club (regolamento da accettare) può ancora correggerlo rifacendo il passo;
  -- lo stile non rimandato resta quello di prima.
  assert complete_registration('Nina', 'Nuova', 2002, 'NUOVA', null, array['milanac'], false, null, null, 'ATT', 9, 'pc', null, null, 86, null)
         = 'ok', 'in attesa: la registrazione si può rifare';
  assert (select overall from profiles where id = auth.uid()) = 86, 'overall corretto prima di entrare';
  assert (select play_style from profiles where id = auth.uid()) = 'Finalizzatore', 'lo stile resta';
end $$;
-- Da solo, fuori dalla registrazione, l'overall non si tocca nemmeno in attesa.
select pg_temp.expect_error($q$update profiles set overall = 99 where id = auth.uid()$q$, 'Solo il Direttivo');
select accept_rules((select max(number) from rules_versions));
-- Entrata nel club: l'overall lo cambia solo il Direttivo, né dalla carta né rifacendo la registrazione.
select pg_temp.expect_error($q$update profiles set overall = 99 where id = auth.uid()$q$, 'Solo il Direttivo');
select pg_temp.expect_error(
  $q$select complete_registration('Nina', 'Nuova', 2002, 'NUOVA', null, array['milanac'], false, null, null, 'ATT', 9, 'pc', null, null, 99, null)$q$,
  'Sei già nel club');
-- Lo stile di gioco invece resta suo (carta).
update profiles set play_style = 'Regista' where id = auth.uid();
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'giocatore', 'entrata nel club';
  assert (select overall from profiles where id = auth.uid()) = 86, 'da membro l''overall non cambia';
  assert (select play_style from profiles where id = auth.uid()) = 'Regista', 'lo stile lo cambia da sé';
end $$;
-- La Sala Direttivo lo sa, con l'overall dichiarato; e il Direttivo lo corregge.
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select body from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000042a2')
         = 'Nuovo ingresso: NUOVA (Nina Nuova) · Giocatore · MILANAC · ATT · overall 86. '
           'Controllate l''overall (si corregge dalla sua carta) e, se non lo conoscete, toglietelo dalla Rosa.',
    'avviso del nuovo ingresso con l''overall dichiarato';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 1, 'con la notifica al Direttivo';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update profiles set overall = 80 where id = '00000000-0000-0000-0000-0000000042a2';
do $$ begin
  assert (select overall from profiles where id = '00000000-0000-0000-0000-0000000042a2') = 80,
    'il Direttivo corregge l''overall dichiarato';
end $$;
reset role;
select pg_temp.as_user(null);
delete from app_config where key = 'signup_mode';
do $$ begin
  assert not has_function_privilege('anon', 'public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text, text)', 'execute')
     and has_function_privilege('authenticated', 'public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text, text)', 'execute'),
    'la registrazione nuova: solo per chi è collegato';
  assert (select count(*) from pg_proc where proname = 'complete_registration') = 1,
    'una sola versione di complete_registration (le app di prima usano i valori predefiniti)';
end $$;

-- ---------------------------------------------------------------- approvazione degli ingressi (0044)
reset role;
select pg_temp.as_user(null);
delete from net.calls;
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
update app_config set value = crypt('prova-test', gen_salt('bf')) where key = 'direttivo_password_hash';
-- Accesa: senza la riga in app_config.
delete from app_config where key = 'signup_approval';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000044a1', 'attesa1@example.com'),
  ('00000000-0000-0000-0000-0000000044a2', 'attesa2@example.com'),
  ('00000000-0000-0000-0000-0000000044a3', 'direttivo44@example.com'),
  ('00000000-0000-0000-0000-0000000044a4', 'libero44@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
do $$ begin
  assert complete_registration('Ugo', 'Attesa', 2000, 'ATTESA', null, array['futuro'], false, null, null, 'DC', 3, 'ps5', null, null, 70, null)
         = 'ok', 'registrato';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'pending', 'resta in attesa del Direttivo';
  assert (select entry_requested_at from profiles where id = auth.uid()) is not null, 'richiesta scritta';
  assert (select rules_accepted_version from profiles where id = auth.uid()) = (select max(number) from rules_versions),
    'regolamento accettato';
  assert (select count(*) from events) = 0, 'in attesa non legge i dati del club';
end $$;
-- La richiesta non la cambia da solo e non si accetta da solo.
select pg_temp.expect_error($q$update profiles set entry_requested_at = null where id = auth.uid()$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select approve_member(auth.uid())$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select signup_approval_status()$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select set_signup_approval(false)$q$, 'Solo il Direttivo');
-- Riaccettare non ripete la richiesta.
select accept_rules((select max(number) from rules_versions));
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a2');
do $$ begin
  assert complete_registration('Ivo', 'Ignoto', 1999, 'IGNOTO', null, array['milanac'], false, null, null, 'ATT', 11, 'ps5', null, null, 60, null)
         = 'ok', 'registrato';
end $$;
select accept_rules((select max(number) from rules_versions));
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from messages where meta->>'type' = 'join_request') = 2, 'una richiesta a testa nella Sala Direttivo';
  assert (select body from messages where meta->>'type' = 'join_request'
          and meta->>'member' = '00000000-0000-0000-0000-0000000044a1')
         = 'Richiesta d''ingresso: ATTESA (Ugo Attesa) · MILANAC FUTURO · DC. Accettala o rifiutala da Rosa e squadre.',
    'testo della richiesta';
  assert (select count(*) from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'join_request' and c.slug = 'direttivo') = 2, 'nella Sala Direttivo';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 2, 'con la notifica al Direttivo';
  assert (select count(*) from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000044a1') = 0, 'non ancora entrato';
end $$;
-- Il Direttivo vede le richieste, accetta il primo e rifiuta il secondo.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert signup_approval_status(), 'accesa di serie';
  assert (select count(*) from profiles where club_role = 'pending' and entry_requested_at is not null) = 2,
    'il Direttivo vede le richieste';
end $$;
select pg_temp.expect_error($q$select approve_member('00000000-0000-0000-0000-0000000044a3')$q$, 'Non ha ancora chiesto');
select approve_member('00000000-0000-0000-0000-0000000044a1');
select approve_member('00000000-0000-0000-0000-0000000044a1');  -- già dentro: niente da fare
select delete_member_account('00000000-0000-0000-0000-0000000044a2');
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000044a1') = 'giocatore', 'accettato';
  assert not exists (select 1 from profiles where id = '00000000-0000-0000-0000-0000000044a2'), 'rifiutato: account eliminato';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'member_approved'
          and body->'users' ? '00000000-0000-0000-0000-0000000044a1') = 1, 'notifica a chi è entrato, una volta';
  assert (select body from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000044a1')
         like 'Nuovo ingresso: ATTESA (Ugo Attesa) · Giocatore · MILANAC FUTURO · DC · overall 70. Accettato da %. '
              'Controllate l''overall (si corregge dalla sua carta).',
    'l''avviso dice chi l''ha accettato';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
do $$ begin
  assert (select count(*) from events) >= 1, 'accettato, legge i dati del club';
end $$;
-- Chi chiede il Direttivo, anche con la sua password, aspetta come gli altri (0052).
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert complete_registration('Dario', 'Diretto', 1990, 'DIRETTO', null, array['milanac'], true, 'prova-test', array['capitano'], 'CC', 8, 'ps5', null, null, 75, null)
         = 'ok', 'chiede il Direttivo con la sua password';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'pending', 'la password non basta: aspetta';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select approve_member('00000000-0000-0000-0000-0000000044a3');
do $$ begin
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000044a3') = 'direttivo',
    'accettato, entra nel Direttivo';
  assert (select direttivo_roles from profiles where id = '00000000-0000-0000-0000-0000000044a3') = array['capitano'],
    'con il suo ruolo';
end $$;
-- Spenta dal Direttivo: si entra subito come prima.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_signup_approval(false);
do $$ begin
  assert not signup_approval_status(), 'spenta';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
do $$ begin
  assert complete_registration('Leo', 'Libero', 2001, 'LIBERO', null, array['milanac'], false, null, null, 'ATT', 7, 'ps5', null, null, 65, null)
         = 'ok', 'registrato';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'giocatore', 'spenta: entrato subito';
  assert (select entry_requested_at from profiles where id = auth.uid()) is null, 'nessuna richiesta';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_signup_approval(true);
do $$ begin
  assert signup_approval_status(), 'riaccesa';
end $$;
-- Nessun Direttivo attivo: nessuno potrebbe accettare, quindi si entra.
reset role;
select pg_temp.as_user(null);
begin;
-- (solo nella prova: di solito l'ultimo del Direttivo non si toglie)
alter table profiles disable trigger direttivo_guard;
update profiles set active = false where club_role = 'direttivo';
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000044a5', 'solo44@example.com');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a5');
do $$ begin
  assert complete_registration('Sole', 'Solo', 2001, 'SOLO', null, array['milanac'], false, null, null, 'ATT', 7, 'ps5', null, null, 65, null)
         = 'ok', 'registrato';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'giocatore', 'senza Direttivo attivo si entra';
end $$;
reset role;
rollback;
select pg_temp.as_user(null);
delete from app_config where key = 'signup_mode';
do $$ begin
  assert not has_function_privilege('authenticated', 'public.entry_needs_approval(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.post_entry_request(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.require_signup_pass(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.signup_approval_on()', 'execute'),
    'funzioni interne non chiamabili dalle app';
  assert not has_function_privilege('anon', 'public.approve_member(uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.approve_member(uuid)', 'execute'),
    'accettare: solo per chi è collegato (e poi solo il Direttivo)';
end $$;

-- ================================================================ pause del club (0045)
-- Marzo 2030: lunedì 4, martedì 5, mercoledì 6, giovedì 7, venerdì 8, lunedì 11, mercoledì 13.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
create function pg_temp.avvisi_pausa() returns int language sql as $$
  select count(*)::int from messages where meta->>'type' = 'club_break'
$$;
do $$ begin
  assert extract(isodow from date '2030-03-04') = 1 and extract(isodow from date '2030-03-13') = 3, 'date delle prove';
  assert italian_day('2030-03-01') = 'venerdì 1° marzo' and italian_day('2026-12-24') = 'giovedì 24 dicembre',
    'giorni in italiano';
end $$;
-- Un giocatore vede le pause ma non le scrive.
select set_config('milanac.now', '2030-03-03 12:00 Europe/Rome', false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error($q$insert into club_breaks (starts_on, ends_on) values ('2030-03-04', '2030-03-04')$q$,
  'row-level security');
-- Il Direttivo mette in pausa tutto il club lunedì e martedì, e il Futuro mercoledì.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into club_breaks (id, starts_on, ends_on, reason) values
  ('00000000-0000-0000-0000-0000000045a1', '2030-03-04', '2030-03-05', '  Carnevale ');
insert into club_breaks (id, starts_on, ends_on, team) values
  ('00000000-0000-0000-0000-0000000045a2', '2030-03-06', '2030-03-06', 'futuro');
select pg_temp.expect_error($q$insert into club_breaks (starts_on, ends_on) values ('2030-03-08', '2030-03-07')$q$,
  'club_breaks_giorni');
select pg_temp.expect_error($q$insert into club_breaks (starts_on, ends_on) values ('2030-02-01', '2030-03-07')$q$,
  'due settimane fa');
do $$ begin
  assert (select reason = 'Carnevale' and created_by = '00000000-0000-0000-0000-00000000000d' from club_breaks
          where id = '00000000-0000-0000-0000-0000000045a1'), 'motivo senza spazi e chi l''ha scritta';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
do $$ begin
  assert (select count(*) from club_breaks) = 2, 'un giocatore vede le pause';
  assert not club_evening('2030-03-04', array['milanac']) and not club_evening('2030-03-05', array['milanac', 'futuro']),
    'tutto il club in pausa';
  assert not club_evening('2030-03-06', array['futuro']) and club_evening('2030-03-06', array['milanac'])
     and club_evening('2030-03-06', array['milanac', 'futuro']),
    'pausa del Futuro: ferma solo chi gioca solo lì';
  assert club_evening('2030-03-07', array['milanac']), 'finita la pausa si torna a giocare';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select body from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'club_break' and c.slug = 'comunicazioni')
         = 'Pausa da lunedì 4 marzo a martedì 5 marzo (Carnevale): niente allenamento né presenze da segnare, '
           'tranne per gli eventi in calendario.', 'avviso a tutto il club';
  assert (select body from messages m join channels c on c.id = m.channel_id
          where m.meta->>'type' = 'club_break' and c.slug = 'futuro')
         = 'Niente serata mercoledì 6 marzo per ' || team_name('futuro')
           || ': niente allenamento né presenze da segnare, tranne per gli eventi in calendario.',
    'avviso solo nel canale del Futuro';
end $$;
-- Lunedì in pausa: niente promemoria, ultima chiamata, assenze né promemoria dei risultati. Chi
-- aveva già risposto resta fino a fine serata, poi la risposta sparisce: non si è giocato.
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-03-04', 'presente', false);
select set_config('milanac.now', '2030-03-04 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-04 18:21 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-04 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-04') = 1, 'fino a fine serata la pausa si può ancora togliere';
end $$;
select set_config('milanac.now', '2030-03-04 23:41 Europe/Rome', false);
select attendance_tick();
select results_reminder_tick();
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' like 'attendance%') = 0, 'in pausa: nessun avviso';
  assert (select count(*) from attendance where date = '2030-03-04') = 0, 'in pausa: nessuna assenza e nessuna risposta';
  assert (select count(*) from daily_jobs where day = '2030-03-04') = 0, 'in pausa: il giorno non si segna';
  assert pg_temp.promemoria_risultati('2030-03-04') = 0, 'in pausa: niente promemoria dei risultati';
end $$;
-- Martedì, sempre in pausa, ma con una partita del MILANAC in calendario: vale per loro.
insert into events (type, title, starts_at, team, created_at) values
  ('torneo', 'Coppa vs Lince', '2030-03-05 21:30 Europe/Rome', 'milanac', '2030-03-01 12:00 Europe/Rome');
select set_config('milanac.now', '2030-03-05 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-05' and auto) = pg_temp.membri('milanac'),
    'partita durante la pausa: assenze solo per chi gioca';
end $$;
-- Mercoledì: pausa del solo Futuro. Chi gioca (anche) nel MILANAC ha la serata.
select set_config('milanac.now', '2030-03-06 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-06 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.avvisi('attendance_reminder', '2030-03-06') = pg_temp.membri('milanac'), 'promemoria al MILANAC';
  assert (select count(*) from attendance where date = '2030-03-06') = pg_temp.membri('milanac'), 'assenze solo del MILANAC';
end $$;
-- Pausa decisa in ritardo: giovedì sera ci sono già le risposte e le assenze automatiche.
-- Messa per sbaglio e tolta subito non cambia niente; lasciata, a fine serata spariscono: non
-- si è giocato.
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-03-07', 'presente', false),
  ('00000000-0000-0000-0000-00000000000d', '2030-03-07', 'assente', false);
select set_config('milanac.now', '2030-03-07 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-07' and auto) = pg_temp.membri(null) - 2,
    'senza pausa: assenze automatiche per chi non ha risposto';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('milanac.now', '2030-03-07 22:00 Europe/Rome', false);
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045a4', '2030-03-07', '2030-03-07');
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045a4';
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045a3', '2030-03-07', '2030-03-07');
reset role;
select pg_temp.as_user(null);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-07') = pg_temp.membri(null),
    'pausa messa per sbaglio e tolta subito: le risposte di stasera ci sono ancora';
end $$;
select set_config('milanac.now', '2030-03-07 23:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-07') = 0, 'risposte e assenze tolte';
  assert (select count(*) from attendance where date = '2030-03-06') = pg_temp.membri('milanac'),
    'gli altri giorni non si toccano';
end $$;
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-07') = 0, 'e non tornano';
end $$;
-- Allungata di un giorno: la risposta per domani resta finché il giorno non si chiude.
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-03-08', 'presente', false);
-- Cambiata, tolta: il club lo sa. Una pausa ormai passata si toglie in silenzio.
delete from messages where meta->>'type' = 'club_break';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
update club_breaks set ends_on = '2030-03-08', reason = 'Ponte' where id = '00000000-0000-0000-0000-0000000045a3';
update club_breaks set reason = 'Ponte di marzo' where id = '00000000-0000-0000-0000-0000000045a3';
update club_breaks set reason = 'Ponte ' where id = '00000000-0000-0000-0000-0000000045a3';
reset role;
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-08') = 1, 'giorno in pausa non ancora chiuso';
  assert not exists (select 1 from daily_jobs where day = '2030-03-08' and job like 'senza%'),
    'pausa allungata: domani è ancora in pausa';
  assert pg_temp.avvisi_pausa() = 1, 'un solo avviso: il motivo da solo non cambia le serate';
  assert (select body from messages where meta->>'type' = 'club_break')
         = 'Pausa cambiata: pausa da giovedì 7 marzo a venerdì 8 marzo (Ponte). '
           'Prima era: niente serata giovedì 7 marzo.', 'avviso con i giorni nuovi e quelli di prima';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045a3';
delete from club_breaks where id in ('00000000-0000-0000-0000-0000000045a1', '00000000-0000-0000-0000-0000000045a2');
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert pg_temp.avvisi_pausa() = 2, 'pausa annullata: un avviso, quelle passate niente';
  assert exists (select 1 from messages where meta->>'type' = 'club_break' and (meta->>'removed')::boolean
                 and body = 'Pausa annullata: pausa da giovedì 7 marzo a venerdì 8 marzo (Ponte) non vale più, '
                            'si gioca come sempre.'), 'testo della pausa annullata';
  assert club_evening('2030-03-08', array['milanac']), 'senza pausa la serata torna';
end $$;
-- Lunedì 11 in pausa, ma alle 20:00 il Direttivo la toglie: nessuno poteva rispondere, quindi
-- nessuno risulta assente. Mercoledì 13 la toglie alle 17:00: serata come sempre.
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045b1', '2030-03-11', '2030-03-11'),
  ('00000000-0000-0000-0000-0000000045b2', '2030-03-13', '2030-03-13');
select set_config('milanac.now', '2030-03-11 18:31 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-11 20:00 Europe/Rome', false);
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045b1';
select set_config('milanac.now', '2030-03-11 20:01 Europe/Rome', false);
delete from net.calls;
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-11') = 0, 'pausa tolta la sera: nessuna assenza automatica';
  assert (select count(*) from net.calls where body->>'kind' like 'attendance%') = 0, 'e nessun avviso';
end $$;
select set_config('milanac.now', '2030-03-13 17:00 Europe/Rome', false);
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045b2';
select set_config('milanac.now', '2030-03-13 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-13' and auto) = pg_temp.membri(null),
    'pausa tolta in tempo: assenze come ogni sera';
end $$;
-- Tolta la pausa di una squadra sola quando il tempo è scaduto: niente assenze per lei, l'altra
-- ha la serata come sempre. Giovedì 14 la pausa del Futuro si toglie alle 18:10.
insert into club_breaks (id, starts_on, ends_on, team, created_at) values
  ('00000000-0000-0000-0000-0000000045b3', '2030-03-14', '2030-03-14', 'futuro', '2030-03-13 12:00 Europe/Rome');
select set_config('milanac.now', '2030-03-14 18:05 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-14 18:10 Europe/Rome', false);
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045b3';
select set_config('milanac.now', '2030-03-14 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert pg_temp.membri('milanac') > 0 and pg_temp.membri(null) > pg_temp.membri('milanac'), 'c''è chi gioca solo nel Futuro';
  assert (select count(*) from attendance where date = '2030-03-14' and auto) = pg_temp.membri('milanac'),
    'assenze solo per chi aveva la serata';
end $$;
-- Venerdì 15: pausa messa per sbaglio alle 18:05, dopo il promemoria, e tolta un minuto dopo.
select set_config('milanac.now', '2030-03-15 18:01 Europe/Rome', false);
select attendance_tick();
insert into club_breaks (id, starts_on, ends_on, created_at) values
  ('00000000-0000-0000-0000-0000000045b4', '2030-03-15', '2030-03-15', '2030-03-15 18:05 Europe/Rome');
select set_config('milanac.now', '2030-03-15 18:06 Europe/Rome', false);
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045b4';
select set_config('milanac.now', '2030-03-15 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-15' and auto) = pg_temp.membri(null),
    'pausa messa e tolta prima della scadenza: serata come sempre';
end $$;
-- Quello che il club legge quando una pausa cambia. Lunedì 18 marzo, a mezzogiorno.
create function pg_temp.ultimo_avviso() returns text language sql as $$
  select c.slug || ': ' || m.body from messages m join channels c on c.id = m.channel_id
  where m.meta->>'type' = 'club_break' order by m.created_at desc, m.id desc limit 1
$$;
create function pg_temp.senza_avvisi() returns void language sql as $$
  delete from messages where meta->>'type' = 'club_break'
$$;
select set_config('milanac.now', '2030-03-18 12:00 Europe/Rome', false);
insert into club_breaks (id, starts_on, ends_on, reason) values
  ('00000000-0000-0000-0000-0000000045c1', '2030-03-15', '2030-03-19', 'Festa');
-- Accorciata a ieri: stasera si gioca, e il club lo deve sapere.
select pg_temp.senza_avvisi();
update club_breaks set ends_on = '2030-03-17' where id = '00000000-0000-0000-0000-0000000045c1';
do $$ begin
  assert pg_temp.ultimo_avviso() = 'comunicazioni: Pausa finita domenica 17 marzo: da oggi si gioca come sempre.',
    'pausa accorciata a ieri: ' || coalesce(pg_temp.ultimo_avviso(), 'nessun avviso');
end $$;
-- Da tutto il club a una squadra sola: l'avviso va a tutti, e dice chi gioca.
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045c2', '2030-03-20', '2030-03-21');
select pg_temp.senza_avvisi();
update club_breaks set team = 'futuro' where id = '00000000-0000-0000-0000-0000000045c2';
do $$ begin
  assert pg_temp.ultimo_avviso() = 'comunicazioni: Pausa cambiata: pausa da mercoledì 20 marzo a giovedì 21 marzo '
    'per MILANAC FUTURO. Prima era: pausa da mercoledì 20 marzo a giovedì 21 marzo.',
    'pausa ristretta a una squadra: ' || coalesce(pg_temp.ultimo_avviso(), 'nessun avviso');
end $$;
-- Tolto un doppione, il club è ancora fermo: nessun «si gioca come sempre».
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045c3', '2030-03-20', '2030-03-22');
select pg_temp.senza_avvisi();
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045c2';
do $$ begin
  assert pg_temp.ultimo_avviso() is null, 'tolto un doppione: ' || pg_temp.ultimo_avviso();
end $$;
-- Tolta la più lunga, resta ferma la prima parte.
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045c4', '2030-03-20', '2030-03-20');
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045c3';
do $$ begin
  assert pg_temp.ultimo_avviso() = 'comunicazioni: Pausa annullata: pausa da mercoledì 20 marzo a venerdì 22 marzo '
    'non vale più. Restano le altre pause in calendario.',
    'tolta una pausa che si sovrappone: ' || coalesce(pg_temp.ultimo_avviso(), 'nessun avviso');
end $$;
delete from club_breaks where id in ('00000000-0000-0000-0000-0000000045c1', '00000000-0000-0000-0000-0000000045c4');
-- Le presenze vere restano: la pausa era del Futuro, il giocatore quel giorno era del MILANAC e
-- poi ha cambiato squadra. Allungarla o eliminare l'account di chi l'ha scritta non le tocca.
insert into club_breaks (id, starts_on, ends_on, team, created_by) values
  ('00000000-0000-0000-0000-0000000045d1', '2030-03-11', '2030-03-13', 'futuro', '00000000-0000-0000-0000-00000000000d');
create temp table squadre_prima as select id, teams from profiles where id = '00000000-0000-0000-0000-0000000044a4';
update profiles set teams = '{milanac}' where id = '00000000-0000-0000-0000-0000000044a4';
delete from attendance where player_id = '00000000-0000-0000-0000-0000000044a4' and date = '2030-03-12';
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-03-12', 'presente', false);
update profiles set teams = '{futuro}' where id = '00000000-0000-0000-0000-0000000044a4';
update club_breaks set created_by = null where id = '00000000-0000-0000-0000-0000000045d1';
update club_breaks set ends_on = '2030-03-14', reason = 'Ponte' where id = '00000000-0000-0000-0000-0000000045d1';
do $$ begin
  assert (select count(*) from attendance where player_id = '00000000-0000-0000-0000-0000000044a4' and date = '2030-03-12') = 1,
    'una pausa che cambia non cancella le presenze dei giorni che c''erano già';
end $$;
update profiles p set teams = s.teams from squadre_prima s where p.id = s.id;
drop table squadre_prima;
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045d1';
-- Spostata ad altri giorni: il club legge anche quelli di prima, che non valgono più.
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000045e1', '2030-03-25', '2030-03-26');
select pg_temp.senza_avvisi();
update club_breaks set starts_on = '2030-03-27', ends_on = '2030-03-28' where id = '00000000-0000-0000-0000-0000000045e1';
do $$ begin
  assert pg_temp.ultimo_avviso() = 'comunicazioni: Pausa cambiata: pausa da mercoledì 27 marzo a giovedì 28 marzo. '
    'Prima era: pausa da lunedì 25 marzo a martedì 26 marzo.',
    'pausa spostata: ' || coalesce(pg_temp.ultimo_avviso(), 'nessun avviso');
end $$;
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045e1';
-- Martedì 19: messa dopo il promemoria e tolta un minuto prima della scadenza. Nessuno fa in tempo.
select set_config('milanac.now', '2030-03-19 18:01 Europe/Rome', false);
select attendance_tick();
insert into club_breaks (id, starts_on, ends_on, created_at) values
  ('00000000-0000-0000-0000-0000000045e2', '2030-03-19', '2030-03-19', '2030-03-19 18:05 Europe/Rome');
select set_config('milanac.now', '2030-03-19 18:29 Europe/Rome', false);
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045e2';
select set_config('milanac.now', '2030-03-19 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-19') = 0,
    'pausa tolta dopo l''ultima chiamata: nessuna assenza automatica';
end $$;
-- Mercoledì 20: da tutto il club al solo Futuro quando la scadenza è passata. Anche chi è in tutte
-- e due le squadre era fermo fino a un attimo prima.
insert into club_breaks (id, starts_on, ends_on, created_at) values
  ('00000000-0000-0000-0000-0000000045e3', '2030-03-20', '2030-03-20', '2030-03-18 12:00 Europe/Rome');
select set_config('milanac.now', '2030-03-20 18:31 Europe/Rome', false);
select attendance_tick();
select set_config('milanac.now', '2030-03-20 19:00 Europe/Rome', false);
update club_breaks set team = 'futuro' where id = '00000000-0000-0000-0000-0000000045e3';
select set_config('milanac.now', '2030-03-20 19:01 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert exists (select 1 from profiles where active and club_role <> 'pending' and teams @> array['milanac', 'futuro']),
    'c''è chi gioca in tutte e due';
  assert (select count(*) from attendance where date = '2030-03-20') = 0,
    'pausa ristretta la sera: nessuna assenza automatica';
end $$;
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045e3';
-- Giovedì 21, in pausa ma con una partita del MILANAC: alle 18:10 la pausa si allunga. Stasera non
-- cambia niente, quindi chi gioca e non risponde resta assente come sempre.
insert into club_breaks (id, starts_on, ends_on, created_at) values
  ('00000000-0000-0000-0000-0000000045e4', '2030-03-21', '2030-03-22', '2030-03-18 12:00 Europe/Rome');
insert into events (type, title, starts_at, team, created_at) values
  ('torneo', 'Coppa vs Orsi', '2030-03-21 21:30 Europe/Rome', 'milanac', '2030-03-18 12:00 Europe/Rome');
select set_config('milanac.now', '2030-03-21 18:10 Europe/Rome', false);
update club_breaks set ends_on = '2030-03-23' where id = '00000000-0000-0000-0000-0000000045e4';
select set_config('milanac.now', '2030-03-21 18:31 Europe/Rome', false);
select attendance_tick();
do $$ begin
  assert (select count(*) from attendance where date = '2030-03-21' and auto) = pg_temp.membri('milanac'),
    'pausa allungata alle 18:10: chi ha la partita di stasera segue le regole di sempre';
end $$;
delete from club_breaks where id = '00000000-0000-0000-0000-0000000045e4';
-- Un account in attesa non vede le pause.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a5');
do $$ begin
  assert (select count(*) from club_breaks) = 0, 'chi non è membro non legge le pause';
end $$;
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);

-- ================================================================ migrazioni più recenti
-- Dalla 0046 in poi ogni migrazione ha i suoi controlli in un file con lo stesso numero.
\ir checks/0046.sql
\ir checks/0047.sql
\ir checks/0048.sql
\ir checks/0049.sql
\ir checks/0050.sql
\ir checks/0051.sql
\ir checks/0052.sql
\ir checks/0053.sql
\ir checks/0055.sql
