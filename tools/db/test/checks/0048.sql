-- Controlli della migrazione 0048: marcatori legati al giocatore, portiere della formazione di
-- quella sera, avviso per le partite spostate o annullate.
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '2031-02-03 23:00 Europe/Rome', false);
-- Iscrizioni aperte solo per creare gli account di prova.
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000480d0', 'direttivo48@example.com'),
  ('00000000-0000-0000-0000-0000000480a1', 'a48@example.com'),
  ('00000000-0000-0000-0000-0000000480a2', 'b48@example.com'),
  ('00000000-0000-0000-0000-0000000480a3', 'c48@example.com'),
  ('00000000-0000-0000-0000-0000000480a4', 'd48@example.com');
update profiles set club_role = 'direttivo', active = true, teams = array['milanac', 'futuro'],
  display_name = 'Capo Quarantotto' where id = '00000000-0000-0000-0000-0000000480d0';
update profiles set club_role = 'giocatore', active = true, teams = array['milanac'],
  field_position = 'ATT', gamertag = null where id::text like '%0000000480a_';
update profiles set display_name = 'Luca  Bomber' where id = '00000000-0000-0000-0000-0000000480a1';
update profiles set display_name = 'Ugo Gemello' where id = '00000000-0000-0000-0000-0000000480a2';
update profiles set display_name = 'Ivo Gemello' where id = '00000000-0000-0000-0000-0000000480a3';
update profiles set display_name = 'Pino Passato', active = false
  where id = '00000000-0000-0000-0000-0000000480a4';

create function pg_temp.gol(p_match uuid, p_player uuid) returns int language sql as $$
  select coalesce((select s.goals from matches m, scorer_goals(m.scorers, m.team, m.scorer_ids) s
                   where m.id = p_match and s.player_id = p_player), 0)
$$;
create function pg_temp.blu(p_match uuid, p_player uuid) returns int language sql as $$
  select count(*)::int from special_cards
  where match_id = p_match and player_id = p_player and kind = 'blu'
$$;

-- ---------------------------------------------------------------- marcatori
-- Un'app vecchia manda solo il testo: gli id li mette il server, solo per i nomi certi.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000480d0');
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, scorers)
values ('00000000-0000-0000-0000-0000000480b1', 'amichevole', 'Prova A', '2031-02-01 21:30 Europe/Rome',
        'milanac', 6, 1, 'luca bomber (3), Gemello, Ospite');
reset role;
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b1')
         = '{"luca bomber": "00000000-0000-0000-0000-0000000480a1"}', 'solo i nomi certi hanno l''id';
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 3, 'tre gol';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 1, 'tripletta: carta blu';
end $$;
-- Cambia nome sulla carta e passa al FUTURO: i gol restano suoi, anche dopo una correzione.
update profiles set display_name = 'Il Bomber', teams = array['futuro']
  where id = '00000000-0000-0000-0000-0000000480a1';
delete from net.calls;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000480d0');
update matches set scorers = 'Luca Bomber (3), Gemello, Ospite, Autogol', goals_for = 6
  where id = '00000000-0000-0000-0000-0000000480b1';
reset role;
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 3,
    'chi cambia nome o squadra tiene i gol';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 1,
    'e la carta blu, alla correzione del risultato';
  assert (select count(*) from net.calls where body->>'kind' = 'special_card') = 0, 'senza un nuovo avviso';
end $$;
-- Il gol in più era un errore: la carta si toglie; rimesso, torna.
update matches set scorers = 'Luca Bomber (2), Gemello' where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 0, 'due gol: niente carta';
end $$;
update matches set scorers = 'Luca Bomber (3), Gemello' where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a1') = 1, 'di nuovo tre: di nuovo la carta';
end $$;
-- Tolto dall'elenco e riscritto: il nome non dice più chi è (oggi si chiama in un altro modo).
update matches set scorers = 'Gemello' where id = '00000000-0000-0000-0000-0000000480b1';
update matches set scorers = 'Luca Bomber, Gemello' where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b1') = '{}', 'nome da riconoscere di nuovo';
end $$;

-- Omonimi: il nome da solo non è di nessuno, l'app nuova dice chi dei due.
update matches set scorers = 'Gemello (3), Ospite',
  scorer_ids = '{"gemello": "00000000-0000-0000-0000-0000000480a3", "ospite": null, "in più": "x"}'
  where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b1')
         = '{"gemello": "00000000-0000-0000-0000-0000000480a3", "ospite": null}', 'solo i nomi del testo';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a3') = 1, 'carta al gemello giusto';
end $$;
-- Era l'altro: cambiano solo gli id, i gol e la carta lo seguono.
update matches set scorer_ids = '{"gemello": "00000000-0000-0000-0000-0000000480a2", "ospite": null}'
  where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a2') = 3, 'gol all''altro';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a3') = 0, 'carta tolta a chi non c''entra';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a2') = 1, 'carta a chi ha segnato';
end $$;
-- Entra un socio che si chiama come l'ospite: i gol dell'ospite restano dell'ospite.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000480a5', 'ospite48@example.com');
update profiles set club_role = 'giocatore', active = true, teams = array['milanac'], display_name = 'Ospite'
  where id = '00000000-0000-0000-0000-0000000480a5';
update matches set notes = 'corretta', scorers = 'Gemello (3), Ospite, Autogol'
  where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b1', '00000000-0000-0000-0000-0000000480a5') = 0, 'ospite confermato: non è lui';
end $$;
-- Valori senza senso: non bloccano il salvataggio e non assegnano gol.
update matches set scorer_ids = '["gemello"]', scorers = 'Gemello' where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b1') = '{}', 'elenco non valido ignorato';
end $$;
update matches set scorer_ids = null, scorers = 'Bomber 99999999999, Ugo Gemello x2'
  where id = '00000000-0000-0000-0000-0000000480b1';
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b1')
         = '{"ugo gemello": "00000000-0000-0000-0000-0000000480a2"}', 'senza id li cerca il server';
end $$;

-- Partita spostata da una squadra all'altra: i nomi si cercano in quella nuova.
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against, scorers)
values ('00000000-0000-0000-0000-0000000480b2', 'amichevole', 'Prova B', '2031-02-01 22:30 Europe/Rome',
        'milanac', 1, 1, 'Il Bomber');
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b2') = '{}', 'non gioca in MILANAC';
end $$;
update matches set team = 'futuro' where id = '00000000-0000-0000-0000-0000000480b2';
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b2', '00000000-0000-0000-0000-0000000480a1') = 1, 'gioca nel FUTURO';
end $$;
update matches set team = 'milanac' where id = '00000000-0000-0000-0000-0000000480b2';
do $$ begin
  assert (select scorer_ids from matches where id = '00000000-0000-0000-0000-0000000480b2') = '{}', 'e tornando indietro no';
end $$;

-- Chi è uscito dal club si riconosce ancora, ma non riceve carte nuove.
delete from net.calls;
update matches set scorers = 'Passato (3)' where id = '00000000-0000-0000-0000-0000000480b2';
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b2', '00000000-0000-0000-0000-0000000480a4') = 3, 'gol di chi è uscito';
  assert pg_temp.blu('00000000-0000-0000-0000-0000000480b2', '00000000-0000-0000-0000-0000000480a4') = 0, 'nessuna carta nuova';
  assert (select count(*) from net.calls where body->>'kind' = 'special_card') = 0, 'nessun avviso';
end $$;

-- Account eliminato: il suo nome non passa a chi arriva dopo, neanche alla correzione.
update matches set scorers = 'Ospite (2)' where id = '00000000-0000-0000-0000-0000000480b2';
delete from auth.users where id = '00000000-0000-0000-0000-0000000480a5';
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000480a6', 'nuovo48@example.com');
update profiles set club_role = 'giocatore', active = true, teams = array['milanac'], display_name = 'Ospite'
  where id = '00000000-0000-0000-0000-0000000480a6';
update matches set scorers = 'Ospite (3)' where id = '00000000-0000-0000-0000-0000000480b2';
do $$ begin
  assert pg_temp.gol('00000000-0000-0000-0000-0000000480b2', '00000000-0000-0000-0000-0000000480a6') = 0,
    'i gol di chi ha eliminato l''account non sono di un omonimo';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000480d0');
select pg_temp.expect_error($q$select resolve_scorers('Ospite', 'milanac')$q$, 'permission denied');
select pg_temp.expect_error($q$select match_goalkeeper('milanac', '2031-02-03')$q$, 'permission denied');
reset role;

-- ---------------------------------------------------------------- portiere
-- Formazione pubblicata lunedì 3 febbraio alle 00:20 (in UTC è ancora domenica).
insert into formations (id, team, module, published_at, published_module, published_players)
values ('00000000-0000-0000-0000-0000000480f1', 'milanac', '4-3-3', '2031-02-03 00:20 Europe/Rome', '4-3-3',
        '{"0": "00000000-0000-0000-0000-0000000480a2"}');
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against) values
  ('00000000-0000-0000-0000-0000000480c1', 'amichevole', 'Prova C', '2031-02-03 21:30 Europe/Rome', 'milanac', 1, 0),
  ('00000000-0000-0000-0000-0000000480c2', 'amichevole', 'Prova D', '2031-02-04 21:30 Europe/Rome', 'milanac', 1, 0),
  ('00000000-0000-0000-0000-0000000480c3', 'amichevole', 'Prova E', '2031-02-02 23:50 Europe/Rome', 'milanac', 1, 0),
  ('00000000-0000-0000-0000-0000000480c4', 'amichevole', 'Prova F', '2031-02-03 21:30 Europe/Rome', 'futuro', 1, 0);
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000480c1')
         = '00000000-0000-0000-0000-0000000480a2', 'formazione di quel giorno: portiere assegnato';
  assert (select count(*) from matches where id in ('00000000-0000-0000-0000-0000000480c2',
          '00000000-0000-0000-0000-0000000480c3', '00000000-0000-0000-0000-0000000480c4')
          and goalkeeper_id is null) = 3, 'formazione di un altro giorno o di un''altra squadra: nessun portiere';
end $$;
-- Scelto a mano, tolto e corretto senza toccarlo.
update matches set goalkeeper_id = '00000000-0000-0000-0000-0000000480a3'
  where id in ('00000000-0000-0000-0000-0000000480c1', '00000000-0000-0000-0000-0000000480c2');
update matches set goalkeeper_id = null
  where id in ('00000000-0000-0000-0000-0000000480c1', '00000000-0000-0000-0000-0000000480c2');
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000480c1')
         = '00000000-0000-0000-0000-0000000480a2', 'tolto: torna quello della formazione di quel giorno';
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000480c2') is null,
    'tolto: senza la formazione di quel giorno resta vuoto';
end $$;
-- Il portiere elimina l'account: la partita resta senza, anche se c'è la formazione di quel giorno.
update matches set goalkeeper_id = '00000000-0000-0000-0000-0000000480a6' where id = '00000000-0000-0000-0000-0000000480c1';
delete from auth.users where id = '00000000-0000-0000-0000-0000000480a6';
do $$ begin
  assert (select goalkeeper_id from matches where id = '00000000-0000-0000-0000-0000000480c1') is null, 'nessuno al suo posto';
end $$;
delete from formations where id = '00000000-0000-0000-0000-0000000480f1';

-- ---------------------------------------------------------------- partita spostata o annullata
create function pg_temp.avviso(p_event text) returns text language sql as $$
  select string_agg(c.slug || ' ' || (m.meta->>'type') || ': ' || m.body, ' | ' order by m.created_at, m.id)
  from messages m join channels c on c.id = m.channel_id
  where m.kind = 'system' and m.meta->>'event' = '00000000-0000-0000-0000-0000000480' || p_event
$$;
create function pg_temp.dimentica() returns void language sql as $$
  delete from messages where kind = 'system' and meta->>'type' in ('event_moved', 'event_cancelled');
  delete from net.calls where true
$$;
insert into events (id, type, title, starts_at, team, created_at, created_by) values
  ('00000000-0000-0000-0000-0000000480e1', 'torneo', 'FVPA Serie B – 3ª giornata vs Real Prova', '2031-02-10 21:30 Europe/Rome',
   'milanac', '2031-02-01 10:00 Europe/Rome', '00000000-0000-0000-0000-0000000480a2'),
  ('00000000-0000-0000-0000-0000000480e2', 'amichevole', 'Amichevole vs AC Lupi', '2031-02-11 21:30 Europe/Rome',
   null, '2031-02-01 10:00 Europe/Rome', null),
  ('00000000-0000-0000-0000-0000000480e3', 'torneo', 'Finale di coppa', '2031-02-12 21:30 Europe/Rome',
   'futuro', '2031-02-03 22:55 Europe/Rome', null),
  ('00000000-0000-0000-0000-0000000480e4', 'torneo', 'Vecchia vs Orsi', '2031-02-03 21:30 Europe/Rome',
   'milanac', '2031-02-01 10:00 Europe/Rome', null),
  ('00000000-0000-0000-0000-0000000480e5', 'allenamento', 'Allenamento vs muro', '2031-02-13 21:30 Europe/Rome',
   'milanac', '2031-02-01 10:00 Europe/Rome', null);
select pg_temp.dimentica();
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000480d0');
-- Un altro giorno, come salva l'app: tutte le colonne.
update events set type = 'torneo', title = 'FVPA Serie B – 3ª giornata vs Real Prova', team = 'milanac',
  starts_at = '2031-02-11 22:00 Europe/Rome', location = null where id = '00000000-0000-0000-0000-0000000480e1';
reset role;
do $$ begin
  assert pg_temp.avviso('e1') = 'milanac event_moved: Partita spostata: vs Real Prova, da lunedì 10 febbraio alle 21:30 '
    || 'a martedì 11 febbraio alle 22:00.', 'spostata a un altro giorno: ' || coalesce(pg_temp.avviso('e1'), 'niente');
  assert (select author_id from messages where meta->>'type' = 'event_moved') = '00000000-0000-0000-0000-0000000480d0',
    'chi l''ha spostata non riceve l''avviso';
  assert (select meta->>'day' from messages where meta->>'type' = 'event_moved') = '2031-02-11', 'il giorno nuovo';
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 1, 'una notifica sola';
end $$;
select pg_temp.dimentica();
-- Quello che non cambia né quando né con chi si gioca non avvisa.
update events set description = 'portate la divisa nuova', location = 'Stadio', party_code = 'ABC123'
  where id = '00000000-0000-0000-0000-0000000480e1';
update events set title = 'FVPA Serie B – 4ª giornata vs Réal Provà', type = 'amichevole'
  where id = '00000000-0000-0000-0000-0000000480e1';
update events set title = 'FVPA Serie B – 4ª giornata vs real  prova!'
  where id = '00000000-0000-0000-0000-0000000480e1';
update events set starts_at = starts_at, team = team where id = '00000000-0000-0000-0000-0000000480e1';
delete from auth.users where id = '00000000-0000-0000-0000-0000000480a2';
do $$ begin
  assert (select created_by from events where id = '00000000-0000-0000-0000-0000000480e1') is null, 'autore eliminato';
  assert pg_temp.avviso('e1') is null, 'nessun avviso: ' || coalesce(pg_temp.avviso('e1'), '');
end $$;
-- L'ora, l'avversario, la squadra.
update events set starts_at = '2031-02-11 21:45 Europe/Rome' where id = '00000000-0000-0000-0000-0000000480e1';
do $$ begin
  assert pg_temp.avviso('e1') like '%Partita spostata: vs real  prova!, martedì 11 febbraio alle 21:45 invece che alle 22:00.',
    'altra ora: ' || coalesce(pg_temp.avviso('e1'), 'niente');
end $$;
select pg_temp.dimentica();
update events set title = 'FVPA Serie B – 4ª giornata vs Dinamo vs Pixel' where id = '00000000-0000-0000-0000-0000000480e1';
do $$ begin
  assert pg_temp.avviso('e1') = 'milanac event_moved: Partita cambiata: vs Dinamo vs Pixel, martedì 11 febbraio alle 21:45. '
    || 'Prima era vs real  prova!.', 'altro avversario: ' || coalesce(pg_temp.avviso('e1'), 'niente');
end $$;
select pg_temp.dimentica();
update events set team = 'futuro' where id = '00000000-0000-0000-0000-0000000480e1';
do $$ begin
  assert pg_temp.avviso('e1') = 'comunicazioni event_moved: Partita cambiata: vs Dinamo vs Pixel, martedì 11 febbraio alle 21:45. '
    || 'La gioca MILANAC FUTURO.', 'altra squadra: ' || coalesce(pg_temp.avviso('e1'), 'niente');
end $$;
select pg_temp.dimentica();
-- Diventa un allenamento, o si elimina: annullata.
update events set type = 'allenamento' where id = '00000000-0000-0000-0000-0000000480e1';
do $$ begin
  assert pg_temp.avviso('e1') = 'futuro event_cancelled: Partita annullata: vs Dinamo vs Pixel, martedì 11 febbraio alle 21:45.',
    'non è più una partita: ' || coalesce(pg_temp.avviso('e1'), 'niente');
end $$;
select pg_temp.dimentica();
update events set type = 'torneo' where id = '00000000-0000-0000-0000-0000000480e1';
delete from events where id = '00000000-0000-0000-0000-0000000480e2';
do $$ begin
  assert pg_temp.avviso('e1') is null, 'un allenamento che diventa partita non avvisa';
  assert pg_temp.avviso('e2') = 'comunicazioni event_cancelled: Partita annullata: vs AC Lupi, martedì 11 febbraio alle 21:30.',
    'eliminata, per tutto il club: ' || coalesce(pg_temp.avviso('e2'), 'niente');
  assert (select count(*) from net.calls where body->>'kind' = 'chat_message') = 1, 'una notifica sola';
end $$;
select pg_temp.dimentica();
-- Creata da cinque minuti: il Direttivo sta ancora correggendo. Dopo dieci avvisa.
update events set starts_at = '2031-02-13 21:30 Europe/Rome' where id = '00000000-0000-0000-0000-0000000480e3';
do $$ begin
  assert pg_temp.avviso('e3') is null, 'appena creata';
end $$;
select set_config('milanac.now', '2031-02-03 23:06 Europe/Rome', false);
update events set title = 'Finale della coppa' where id = '00000000-0000-0000-0000-0000000480e3';
do $$ begin
  assert pg_temp.avviso('e3') is null, 'titolo senza avversario ritoccato';
end $$;
delete from events where id = '00000000-0000-0000-0000-0000000480e3';
-- Partite passate: cancellate o corrette in silenzio; rimandata a un altro giorno, avvisa.
update events set starts_at = '2031-02-03 21:00 Europe/Rome' where id = '00000000-0000-0000-0000-0000000480e4';
do $$ begin
  assert pg_temp.avviso('e3') = 'futuro event_cancelled: Partita annullata: Finale della coppa, giovedì 13 febbraio alle 21:30.',
    'senza avversario resta il titolo: ' || coalesce(pg_temp.avviso('e3'), 'niente');
  assert pg_temp.avviso('e4') is null, 'orario di una partita passata corretto';
end $$;
update events set starts_at = '2031-02-17 21:30 Europe/Rome' where id = '00000000-0000-0000-0000-0000000480e4';
do $$ begin
  assert pg_temp.avviso('e4') like '%da lunedì 3 febbraio alle 21:00 a lunedì 17 febbraio alle 21:30.', 'rimandata';
end $$;
select pg_temp.dimentica();
select set_config('milanac.now', '2031-02-20 10:00 Europe/Rome', false);
-- Il risultato collegato resta quando si elimina la partita dal calendario.
update matches set event_id = '00000000-0000-0000-0000-0000000480e4' where id = '00000000-0000-0000-0000-0000000480c1';
delete from events where id in ('00000000-0000-0000-0000-0000000480e4', '00000000-0000-0000-0000-0000000480e1');
do $$ begin
  assert (select count(*) from messages where meta->>'type' in ('event_moved', 'event_cancelled')) = 0, 'partite passate eliminate in silenzio';
  assert (select event_id is null from matches where id = '00000000-0000-0000-0000-0000000480c1'), 'il risultato resta';
end $$;
-- Gli allenamenti non avvisano (il messaggio parla di partite).
select set_config('milanac.now', '2031-02-03 23:30 Europe/Rome', false);
update events set starts_at = '2031-02-14 21:30 Europe/Rome' where id = '00000000-0000-0000-0000-0000000480e5';
delete from events where id = '00000000-0000-0000-0000-0000000480e5';
do $$ begin
  assert (select count(*) from messages where meta->>'type' in ('event_moved', 'event_cancelled')) = 0, 'allenamento';
end $$;

-- ---------------------------------------------------------------- dopo mezzanotte
-- L'app 1.1.0 propone il giorno di oggi: il risultato salvato di notte andrebbe a stasera, che deve
-- ancora venire. Gli altri giorni, le partite da giocare e quelle salvate di giorno non si toccano.
create function pg_temp.giocata(p_match text) returns text language sql as $$
  select to_char(played_at at time zone 'Europe/Rome', 'DD/MM HH24:MI') from matches
  where id = ('00000000-0000-0000-0000-0000000480' || p_match)::uuid
$$;
select set_config('milanac.now', '2031-02-05 00:40 Europe/Rome', false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000480d0');
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against) values
  ('00000000-0000-0000-0000-0000000480d1', 'amichevole', 'Appena finita', '2031-02-05 21:30 Europe/Rome', 'milanac', 2, 1),
  ('00000000-0000-0000-0000-0000000480d2', 'amichevole', 'Data giusta', '2031-02-04 21:30 Europe/Rome', 'milanac', 2, 1),
  ('00000000-0000-0000-0000-0000000480d3', 'amichevole', 'Domani', '2031-02-06 21:30 Europe/Rome', 'milanac', 2, 1),
  ('00000000-0000-0000-0000-0000000480d4', 'amichevole', 'Da giocare', '2031-02-05 21:30 Europe/Rome', 'milanac', null, null);
select set_config('milanac.now', '2031-02-05 08:00 Europe/Rome', false);
insert into matches (id, kind, opponent, played_at, team, goals_for, goals_against) values
  ('00000000-0000-0000-0000-0000000480d5', 'amichevole', 'Di giorno', '2031-02-05 21:30 Europe/Rome', 'milanac', 2, 1);
reset role;
do $$ begin
  assert pg_temp.giocata('d1') = '04/02 21:30', 'la partita appena finita è di ieri sera: ' || pg_temp.giocata('d1');
  assert pg_temp.giocata('d2') = '04/02 21:30' and pg_temp.giocata('d3') = '06/02 21:30'
     and pg_temp.giocata('d4') = '05/02 21:30' and pg_temp.giocata('d5') = '05/02 21:30', 'le altre restano dove sono';
end $$;

-- Si rimette tutto com'era per i controlli che seguono.
delete from matches where id::text like '%0000000480__';
delete from auth.users where id::text like '%0000000480__';
delete from app_config where key = 'signup_mode';
delete from net.calls;
select pg_temp.as_user(null);
select set_config('milanac.now', '', false);
