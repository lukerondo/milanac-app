-- Controlli della migrazione 0047.
-- Lunedì 1 aprile 2030, ore 20:00: una formazione del Futuro con due titolari, uno in panchina, uno che
-- ha detto che non c'è e uno segnato assente in automatico. Il Direttivo la prepara e la pubblica.
begin;
select set_config('milanac.now', '2030-04-01 20:00 Europe/Rome', true);
insert into app_config (key, value) values ('signup_mode', 'aperte')
on conflict (key) do update set value = excluded.value;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000047a1', 'f47a1@example.com'),
  ('00000000-0000-0000-0000-0000000047a2', 'f47a2@example.com'),
  ('00000000-0000-0000-0000-0000000047a3', 'f47a3@example.com'),
  ('00000000-0000-0000-0000-0000000047a4', 'f47a4@example.com'),
  ('00000000-0000-0000-0000-0000000047a5', 'f47a5@example.com');
update profiles set club_role = 'giocatore', active = true, teams = array['futuro'], display_name = v.nome
  from (values ('00000000-0000-0000-0000-0000000047a1'::uuid, 'QUARANTA'),
               ('00000000-0000-0000-0000-0000000047a2', 'CINQUANTA'),
               ('00000000-0000-0000-0000-0000000047a3', 'SESSANTA'),
               ('00000000-0000-0000-0000-0000000047a4', 'SETTANTA'),
               ('00000000-0000-0000-0000-0000000047a5', 'OTTANTA')) v (id, nome)
  where profiles.id = v.id;
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000047a4', '2030-04-01', 'assente', false),
  ('00000000-0000-0000-0000-0000000047a5', '2030-04-01', 'assente', true),
  -- Assente ieri: stasera è in panchina come gli altri.
  ('00000000-0000-0000-0000-0000000047a3', '2030-03-29', 'assente', false);

set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('test.f47', save_formation(null, 'futuro', '4-4-2',
  '[{"slot_index": 0, "x": 0.5, "y": 0.9, "label": "POR", "player_id": "00000000-0000-0000-0000-0000000047a1"},
    {"slot_index": 9, "x": 0.3, "y": 0.2, "label": "ATT", "player_id": "00000000-0000-0000-0000-0000000047a3"}]')::text, true);
-- Pubblica quella che ha davanti; intanto, da un altro telefono, la bozza ha già messo SESSANTA.
update formations set published_at = now(), published_module = '4-4-2',
  published_players = '{"0": "00000000-0000-0000-0000-0000000047a1", "9": "00000000-0000-0000-0000-0000000047a2"}'
  where id = current_setting('test.f47')::uuid;
reset role;
do $$
declare testo text := (select body from messages where meta->>'id' = current_setting('test.f47'));
begin
  assert testo like 'Formazione MILANAC FUTURO (4-4-2): POR QUARANTA, ATT CINQUANTA%',
    'titolari pubblicati, non quelli della bozza: ' || testo;
  assert testo like '%Panchina: %SESSANTA%', 'chi non gioca e può esserci è in panchina: ' || testo;
  assert testo not like '%SETTANTA%' and testo not like '%OTTANTA%', 'gli assenti non sono in panchina: ' || testo;
end $$;

-- La bozza ha già un altro modulo: i nomi sì, un ruolo sbagliato no. (Nella stessa transazione l'ora
-- non avanza: per pubblicare di nuovo si toglie quella di prima.)
delete from messages where meta->>'id' = current_setting('test.f47');
update formations set published_at = null where id = current_setting('test.f47')::uuid;
set local role authenticated;
select save_formation(current_setting('test.f47')::uuid, 'futuro', '3-5-2',
  '[{"slot_index": 9, "x": 0.1, "y": 0.5, "label": "ES", "player_id": null}]');
update formations set published_at = now(), published_module = '4-4-2',
  published_players = '{"9": "00000000-0000-0000-0000-0000000047a2"}'
  where id = current_setting('test.f47')::uuid;
reset role;
do $$
declare testo text := (select body from messages where meta->>'id' = current_setting('test.f47'));
begin
  assert testo like 'Formazione MILANAC FUTURO (4-4-2): CINQUANTA. Panchina: %', 'senza ruolo: ' || testo;
end $$;

-- Un assente schierato lo stesso resta tra i titolari.
delete from messages where meta->>'id' = current_setting('test.f47');
update formations set published_at = null where id = current_setting('test.f47')::uuid;
update formations set published_at = now(), module = '4-4-2',
  published_players = '{"0": "00000000-0000-0000-0000-0000000047a4"}'
  where id = current_setting('test.f47')::uuid;
do $$ begin
  assert (select body from messages where meta->>'id' = current_setting('test.f47')) like '%: %SETTANTA. Panchina: %',
    'titolare anche se assente';
end $$;
rollback;
