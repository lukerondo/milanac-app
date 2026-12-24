-- Controlli della migrazione 0052: chi chiede il Direttivo aspetta, accettato come giocatore,
-- Termini d'uso ed età minima, notifiche a chi aspetta, account che non c'è più.
reset role;
select pg_temp.as_user(null);
delete from net.calls where true;
-- Le condizioni vere del club: approvazione accesa, password del club e del Direttivo.
delete from app_config where key in ('signup_approval', 'signup_mode');
insert into app_config (key, value) values ('signup_password_hash', crypt('club-test-52', gen_salt('bf', 4)))
on conflict (key) do update set value = excluded.value;
update app_config set value = crypt('prova-test', gen_salt('bf', 4)) where key = 'direttivo_password_hash';
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000052a1', 'intruso52@example.com', '{"provider":"google"}'),
  ('00000000-0000-0000-0000-0000000052a2', 'capitano52@example.com', '{"provider":"google"}'),
  ('00000000-0000-0000-0000-0000000052a3', 'furbo52@example.com', '{"provider":"google"}'),
  ('00000000-0000-0000-0000-0000000052a4', 'vecchia52@example.com', '{"provider":"google"}');

-- ---------------------------------------------------------------- l'attacco
-- Un accesso Google nuovo che conosce tutte e due le password: resta fuori ad aspettare.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a1');
do $$ begin
  assert complete_registration('Ivan', 'Intruso', 1990, 'INTRUSO', null, array['milanac', 'futuro'], true,
           'prova-test', array['capitano', 'presenze'], 'CC', 8, 'ps5', null, 'club-test-52', 75, null,
           '2026-12-24') = 'ok', 'le password sono giuste: la registrazione si salva';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'pending', 'le password non bastano: aspetta';
  assert not is_direttivo() and not is_member(), 'nessun potere mentre aspetta';
  assert (select count(*) from profiles) = 1, 'vede solo il suo profilo';
  assert (select count(*) from profile_private) = 1, 'e solo i suoi dati anagrafici';
  assert (select count(*) from messages) = 0 and (select count(*) from events) = 0, 'niente chat né calendario';
end $$;
select pg_temp.expect_error($q$select approve_member(auth.uid())$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select approve_as_player(auth.uid(), 'milanac')$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select set_signup_approval(false)$q$, 'Solo il Direttivo');
select pg_temp.expect_error($q$select delete_member_account('00000000-0000-0000-0000-0000000044a1')$q$, 'Solo il Direttivo');
-- Il giro lungo: chiede di entrare come giocatore e, mentre aspetta, passa al Direttivo. La
-- Sala Direttivo lo legge da una richiesta nuova.
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a3');
do $$ begin
  assert complete_registration('Fulvio', 'Furbo', 1995, 'FURBO', null, array['futuro'], false, null, null, 'DC', 4,
           'ps5', null, 'club-test-52', 70, null, '2026-12-24') = 'ok', 'iscritto come giocatore';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert complete_registration('Fulvio', 'Furbo', 1995, 'FURBO', null, array['futuro'], false, null, null, 'DC', 5,
           'ps5', null, null, 71, null, '2026-12-24') = 'ok', 'rifà i passi con lo stesso ruolo';
  assert complete_registration('Fulvio', 'Furbo', 1995, 'FURBO', null, array['futuro'], true, 'prova-test',
           array['it'], 'DC', 5, 'ps5', null, null, 71, null, '2026-12-24') = 'ok', 'e poi chiede il Direttivo';
  assert (select club_role from profiles where id = auth.uid()) = 'pending', 'sempre in attesa';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select body from messages where meta->>'type' = 'join_request'
          and meta->>'member' = '00000000-0000-0000-0000-0000000052a1')
         = 'Richiesta d''ingresso nel DIRETTIVO: INTRUSO (Ivan Intruso) · MILANAC e MILANAC FUTURO · CC. '
           'Accettala o rifiutala da Rosa e squadre.', 'la richiesta dice che vuole il Direttivo';
  assert (select array_agg(split_part(body, ':', 1) order by created_at, body) from messages
          where meta->>'type' = 'join_request' and meta->>'member' = '00000000-0000-0000-0000-0000000052a3')
         = array['Richiesta d''ingresso', 'Richiesta d''ingresso nel DIRETTIVO'],
    'chi cambia ruolo mentre aspetta manda una richiesta nuova, chi ripete la stessa no';
end $$;

-- ---------------------------------------------------------------- accettato come giocatore
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');  -- un giocatore
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000052a1', 'milanac')$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000052a1', 'inter')$q$, 'Squadra non valida');
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000052a1', null)$q$, 'Squadra non valida');
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000052ff', 'futuro')$q$, 'Membro non trovato');
-- Chi non ha ancora chiesto di entrare no, e non gli cambia niente.
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000052a2', 'futuro')$q$, 'Non ha ancora chiesto');
-- Chi è già nel Direttivo non si retrocede da qui.
select pg_temp.expect_error(
  $q$select approve_as_player('00000000-0000-0000-0000-0000000044a3', 'futuro')$q$, 'già stato accettato nel Direttivo');
select approve_as_player('00000000-0000-0000-0000-0000000052a1', 'futuro');
select approve_as_player('00000000-0000-0000-0000-0000000052a1', 'milanac');  -- già dentro: niente da fare
do $$ declare p profiles; begin
  select * into p from profiles where id = '00000000-0000-0000-0000-0000000052a1';
  assert p.club_role = 'giocatore' and p.requested_role = 'giocatore', 'entrato come giocatore';
  assert p.direttivo_roles = '{}', 'senza le etichette del Direttivo';
  assert p.teams = array['futuro'], 'nella squadra scelta da chi l''ha accettato';
  assert (select club_role from profiles where id = '00000000-0000-0000-0000-0000000044a3') = 'direttivo',
    'chi era nel Direttivo ci resta';
end $$;
-- Chi viene accettato nel Direttivo ci entra con i suoi ruoli.
select approve_member('00000000-0000-0000-0000-0000000052a3');
do $$ begin
  assert (select club_role = 'direttivo' and direttivo_roles = array['it'] from profiles
          where id = '00000000-0000-0000-0000-0000000052a3'), 'accettato nel Direttivo';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from net.calls where body->>'kind' = 'member_approved'
          and body->'users' ? '00000000-0000-0000-0000-0000000052a1') = 1, 'avvisato una volta sola';
  assert (select body from messages where meta->>'type' = 'new_member'
          and meta->>'member' = '00000000-0000-0000-0000-0000000052a1')
         like 'Nuovo ingresso: INTRUSO (Ivan Intruso) · Giocatore · MILANAC FUTURO · CC · overall 75. Accettato da %',
    'l''avviso del nuovo ingresso dice il ruolo vero';
end $$;

-- Il primo del Direttivo entra ancora da solo: nessuno potrebbe accettarlo.
begin;
alter table profiles disable trigger direttivo_guard;
update profiles set active = false where club_role = 'direttivo';
insert into auth.users (id, email, raw_app_meta_data)
values ('00000000-0000-0000-0000-0000000052a9', 'primo52@example.com', '{"provider":"google"}');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a9');
do $$ begin
  assert complete_registration('Primo', 'Fondatore', 1985, 'PRIMO', null, array['milanac'], true, 'prova-test',
           array['fondatore'], 'CC', 10, 'ps5', null, 'club-test-52', 80, null, '2026-12-24') = 'ok', 'registrato';
end $$;
select accept_rules((select max(number) from rules_versions));
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'direttivo', 'il primo entra nel Direttivo';
end $$;
reset role;
rollback;
select pg_temp.as_user(null);

-- ---------------------------------------------------------------- età minima
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a2');
do $$
declare
  anno int := extract(year from now() at time zone 'Europe/Rome')::int;
begin
  begin
    perform complete_registration('Piero', 'Piccolo', anno - 13, 'PICCOLO', null, array['milanac'], false, null, null,
      'ATT', 9, 'ps5', null, 'club-test-52', 60, null, '2026-12-24');
    raise exception 'un tredicenne non si deve iscrivere';
  exception when others then
    assert sqlerrm = 'Per iscriverti devi avere almeno 14 anni', sqlerrm;
  end;
  begin
    perform complete_registration('Piero', 'Piccolo', anno + 1, 'PICCOLO', null, array['milanac'], false, null, null,
      'ATT', 9, 'ps5', null, 'club-test-52', 60, null, '2026-12-24');
    raise exception 'un anno futuro non è valido';
  exception when others then
    assert sqlerrm = 'Anno di nascita non valido', sqlerrm;
  end;
  assert not exists (select 1 from profile_private where id = auth.uid() and birth_year is not null),
    'rifiutato: non resta scritto niente';
  assert complete_registration('Piero', 'Grande', anno - 14, 'GRANDE', null, array['milanac'], false, null, null,
           'ATT', 9, 'ps5', null, 'club-test-52', 60, null, '2026-12-24') = 'ok', 'a 14 anni ci si iscrive';
end $$;
-- Chi è già nel club ed è più giovane non resta chiuso fuori dai suoi dati.
reset role;
select pg_temp.as_user(null);
update profile_private set birth_year = extract(year from now())::int - 10
where id = '00000000-0000-0000-0000-0000000044a1';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
update profile_private set first_name = 'Ugo' where id = auth.uid();
do $$ begin
  assert (select first_name from profile_private where id = auth.uid()) = 'Ugo', 'i suoi dati si salvano ancora';
end $$;

-- ---------------------------------------------------------------- termini d'uso
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a2');
do $$ begin
  assert (select array_agg(version) from terms_consents) = array['2026-12-24'], 'ognuno legge il proprio consenso';
end $$;
-- Non si riscrive né si toglie da soli.
select pg_temp.expect_error(
  $q$insert into terms_consents (user_id, version) values (auth.uid(), 'inventata')$q$, 'permission denied');
select pg_temp.expect_error(
  $q$update terms_consents set accepted_at = '2020-01-01' where user_id = auth.uid()$q$, 'permission denied');
select pg_temp.expect_error($q$delete from terms_consents where user_id = auth.uid()$q$, 'permission denied');
select pg_temp.expect_error(
  $q$select complete_registration('Piero', 'Grande', 2000, 'GRANDE', null, array['milanac'], false, null, null, 'ATT', 9, 'ps5', null, null, 60, null, repeat('9', 21))$q$,
  'Versione dei Termini non valida');
-- L'app di prima non la manda (qui con i nomi, come arriva da PostgREST): si iscrive lo stesso.
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a4');
do $$ begin
  assert complete_registration(
           p_first_name => 'Vito', p_last_name => 'Vecchia', p_birth_year => 1999, p_display_name => 'VITO',
           p_motto => null, p_teams => array['milanac'], p_direttivo => false, p_direttivo_password => null,
           p_direttivo_roles => '{}', p_field_position => 'ATT', p_shirt_number => 9, p_platform => 'pc',
           p_face => null, p_club_password => 'club-test-52', p_overall => 70, p_play_style => null)
         = 'ok', 'app di prima: iscritto';
  assert (select count(*) from terms_consents) = 0, 'senza versione non si scrive nessun consenso';
end $$;
reset role;
select pg_temp.as_user(null);
do $$ begin
  assert (select count(*) from terms_consents
          where user_id = '00000000-0000-0000-0000-0000000052a3') = 1, 'rifare i passi non lo ripete';
end $$;

-- ---------------------------------------------------------------- notifiche a chi aspetta
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a4');
create function pg_temp.iscrivi_browser(p_nome text) returns void language sql as $$
  select register_web_push('https://fcm.googleapis.com/fcm/send/' || p_nome, repeat('A', 87), repeat('B', 22))
$$;
-- Iscrizione a metà (il regolamento non è ancora accettato): non ha chiesto niente.
select pg_temp.expect_error($q$select pg_temp.iscrivi_browser('52-a')$q$, 'per i membri del club');
select accept_rules((select max(number) from rules_versions));
select pg_temp.iscrivi_browser('52-a');
do $$ begin
  assert (select club_role from profiles where id = auth.uid()) = 'pending', 'aspetta';
  assert (select count(*) from web_push_subscriptions) = 1, 'il suo browser riceverà l''avviso';
end $$;
-- Sospeso dal Direttivo mentre aspetta: niente.
reset role;
select pg_temp.as_user(null);
update profiles set active = false where id = '00000000-0000-0000-0000-0000000052a4';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000052a4');
select pg_temp.expect_error($q$select pg_temp.iscrivi_browser('52-b')$q$, 'per i membri del club');

-- ---------------------------------------------------------------- l'account c'è ancora?
reset role;
set role anon;
select pg_temp.as_user(null);
do $$ begin
  assert account_exists('00000000-0000-0000-0000-0000000052a4'), 'aspetta ancora: l''account c''è';
  assert not account_exists(null), 'senza id: no';
end $$;
reset role;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select delete_member_account('00000000-0000-0000-0000-0000000052a4');
reset role;
set role anon;
select pg_temp.as_user(null);
do $$ begin
  assert not account_exists('00000000-0000-0000-0000-0000000052a4'), 'rifiutato: l''account non c''è più';
end $$;
reset role;
do $$ begin
  assert not exists (select 1 from terms_consents where user_id = '00000000-0000-0000-0000-0000000052a4')
     and not exists (select 1 from web_push_subscriptions where user_id = '00000000-0000-0000-0000-0000000052a4'),
    'con l''account spariscono anche consenso e browser';
  assert not has_table_privilege('anon', 'public.terms_consents', 'select')
     and has_table_privilege('service_role', 'public.terms_consents', 'select'), 'consensi: permessi';
  assert not has_function_privilege('anon', 'public.approve_as_player(uuid, text)', 'execute')
     and has_function_privilege('authenticated', 'public.approve_as_player(uuid, text)', 'execute')
     and not has_function_privilege('authenticated', 'public.entry_needs_approval(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.post_entry_request(uuid)', 'execute')
     and not has_function_privilege('anon', 'public.register_web_push(text, text, text)', 'execute'),
    'chi può chiamare che cosa';
end $$;
delete from app_config where key = 'signup_password_hash';
