-- Controlli della migrazione 0049.
-- "Chiama in lobby" scrive anche nel canale della squadra, una volta per chiamata; solo il
-- Direttivo, e nessuno può scrivere a mano un messaggio che sembri una chiamata.
begin;
select set_config('milanac.now', '2027-01-11 21:20 Europe/Rome', true);
insert into events (id, type, title, starts_at, team, party_code) values
  ('00000000-0000-0000-0000-000000004901', 'torneo', 'FVPA – 3ª giornata vs Lupi',
   '2027-01-11 21:30 Europe/Rome', 'milanac', ' MILANAC21 '),
  ('00000000-0000-0000-0000-000000004902', 'amichevole', 'Amichevole vs Orsi',
   '2027-01-11 21:45 Europe/Rome', 'futuro', null),
  ('00000000-0000-0000-0000-000000004903', 'torneo', 'Coppa del club',
   '2027-01-11 21:30 Europe/Rome', null, null);
create function pg_temp.chiamate(p_event text) returns text language sql security definer as $$
  select string_agg(c.slug || ' | ' || m.body, E'\n' order by m.created_at)
  from public.messages m join public.channels c on c.id = m.channel_id
  where m.kind = 'system' and m.meta->>'type' = 'lobby_call' and m.meta->>'event' = p_event
$$;

-- Un giocatore non chiama, e non può nemmeno scrivere il messaggio da sé.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-000000004901')$q$, 'Solo il Direttivo');
select pg_temp.expect_error(
  $q$insert into messages (channel_id, author_id, kind, body, meta)
     select id, '00000000-0000-0000-0000-0000000044a4', 'system', 'Tutti in lobby!',
            '{"type": "lobby_call"}'
     from channels where slug = 'comunicazioni'$q$, 'row-level security');
reset role;
do $$ begin
  assert pg_temp.chiamate('00000000-0000-0000-0000-000000004901') is null,
    'nessun messaggio senza la chiamata del Direttivo';
end $$;

-- Chi non è entrato nell'app non la può nemmeno chiamare.
set local role anon;
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-000000004901')$q$, 'permission denied');
reset role;

-- Il Direttivo: il messaggio con l'ora italiana e il codice nel canale della squadra, la
-- notifica personale una volta sola; una chiamata rifiutata non scrive niente.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select call_to_lobby('00000000-0000-0000-0000-000000004901');
select call_to_lobby('00000000-0000-0000-0000-000000004902');
select call_to_lobby('00000000-0000-0000-0000-000000004903');
select pg_temp.expect_error(
  $q$select call_to_lobby('00000000-0000-0000-0000-000000004901')$q$, 'chiamata da poco');
reset role;
do $$ begin
  assert pg_temp.chiamate('00000000-0000-0000-0000-000000004901')
    = 'milanac | Tutti in lobby! FVPA – 3ª giornata vs Lupi, ore 21:30. Party: MILANAC21',
    'squadra, ora e codice';
  assert pg_temp.chiamate('00000000-0000-0000-0000-000000004902')
    = 'futuro | Tutti in lobby! Amichevole vs Orsi, ore 21:45', 'senza codice';
  assert pg_temp.chiamate('00000000-0000-0000-0000-000000004903')
    = 'comunicazioni | Tutti in lobby! Coppa del club, ore 21:30',
    'la partita di tutto il club va in Comunicazioni';
  assert (select count(*) from net.calls
          where body->>'kind' = 'match_reminder' and body->>'when' = 'chiamata'
            and body->>'id' = '00000000-0000-0000-0000-000000004901') = 1,
    'una notifica personale per chiamata';
end $$;

-- Senza canali la chiamata parte lo stesso.
delete from channels where slug in ('futuro', 'comunicazioni');
select set_config('milanac.now', '2027-01-11 21:30 Europe/Rome', true);
set local role authenticated;
select call_to_lobby('00000000-0000-0000-0000-000000004902');
reset role;
select pg_temp.as_user(null);
rollback;
