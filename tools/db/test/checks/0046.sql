-- Controlli della migrazione 0046.
-- Aprile 2030: lunedì 1, martedì 2, mercoledì 3, giovedì 4, sabato 6.
reset role;
select pg_temp.as_user(null);
delete from net.calls;
create function pg_temp.cambi(giorno date) returns int language sql as $$
  select count(*)::int from messages where meta->>'type' = 'late_change' and meta->>'day' = giorno::text
$$;
do $$ begin
  assert extract(isodow from date '2030-04-01') = 1 and extract(isodow from date '2030-04-06') = 6, 'date delle prove';
end $$;

-- ---------------------------------------------------------------- fin quando si risponde
select set_config('milanac.now', '2030-04-01 12:00 Europe/Rome', false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
-- L'attacco: mille giorni futuri con una richiesta sola.
select pg_temp.expect_error(
  $q$insert into attendance (player_id, date, status)
     select auth.uid(), date '2030-04-01' + i, 'presente' from generate_series(0, 999) i$q$,
  'row-level security');
do $$ begin
  assert (select count(*) from attendance where player_id = auth.uid() and date >= '2030-04-01') = 0,
    'mille giorni in un colpo: rifiutati tutti';
end $$;
-- Da oggi al sessantaduesimo giorno sì, quello dopo no (nemmeno spostando una risposta).
insert into attendance (player_id, date, status)
  select auth.uid(), date '2030-04-01' + i, 'presente' from generate_series(0, 62) i;
select pg_temp.expect_error(
  $q$insert into attendance (player_id, date, status) values (auth.uid(), date '2030-04-01' + 63, 'presente')$q$,
  'row-level security');
select pg_temp.expect_error(
  $q$update attendance set date = date '2030-04-01' + 400 where player_id = auth.uid() and date = '2030-04-01'$q$,
  'row-level security');
-- Una risposta lontana scritta prima della regola si può ancora togliere, non cambiare.
reset role;
insert into attendance (player_id, date, status) values
  ('00000000-0000-0000-0000-0000000044a4', '2031-04-01', 'presente');
set role authenticated;
select pg_temp.expect_error(
  $q$update attendance set status = 'assente' where player_id = auth.uid() and date = '2031-04-01'$q$,
  'row-level security');
delete from attendance where player_id = auth.uid() and date = '2031-04-01';
-- "Annulla": la propria risposta si toglie finché le risposte sono aperte.
delete from attendance where player_id = auth.uid() and date > '2030-04-01';
do $$ begin
  assert (select count(*) from attendance where player_id = auth.uid() and date >= '2030-04-01') = 1,
    'risposte tolte, resta quella di stasera';
end $$;
-- Il Direttivo segna anche più avanti.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
insert into attendance (player_id, date, status) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-08-01', 'assente');
delete from attendance where date = '2030-08-01';

-- ---------------------------------------------------------------- sollecitare chi manca
reset role;
begin;
insert into app_config (key, value) values
  ('notify_url', 'https://example.invalid/functions/v1/notify'), ('notify_secret', 's3greto')
on conflict (key) do nothing;
delete from net.calls;
delete from device_tokens;
delete from web_push_subscriptions;
insert into device_tokens (token, user_id, platform) values
  ('prova-0046', '00000000-0000-0000-0000-0000000044a1', 'android');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error($q$select remind_attendance()$q$, 'Solo il Direttivo');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select set_config('milanac.now', '2030-04-01 16:00 Europe/Rome', false);
do $$ begin
  assert remind_attendance() = 1, 'solo uno di chi manca riceve le notifiche';
end $$;
select set_config('milanac.now', '2030-04-01 16:14 Europe/Rome', false);
select pg_temp.expect_error($q$select remind_attendance()$q$, 'un quarto d''ora');
select set_config('milanac.now', '2030-04-01 16:15 Europe/Rome', false);
select remind_attendance();
select set_config('milanac.now', '2030-04-01 18:30 Europe/Rome', false);
select pg_temp.expect_error($q$select remind_attendance()$q$, 'si sono chiuse alle 18:30');
reset role;
do $$ begin
  assert (select array_agg(jsonb_array_length(body->'users')) from net.calls where body->>'kind' = 'attendance_reminder')
         = array[pg_temp.membri(null) - 1, pg_temp.membri(null) - 1], 'due solleciti a chi manca (uno aveva già risposto)';
  assert not (select body->'users' ? '00000000-0000-0000-0000-0000000044a4' from net.calls
              where body->>'kind' = 'attendance_reminder' limit 1), 'non a chi ha già risposto';
  assert not (select body->'users' ? '00000000-0000-0000-0000-0000000044a5' from net.calls
              where body->>'kind' = 'attendance_reminder' limit 1), 'non a chi aspetta di entrare';
end $$;
-- Chi ha spento le notifiche delle presenze non conta tra chi le riceve.
update profiles set notify_prefs = '{"presenze": false}' where id = '00000000-0000-0000-0000-0000000044a1';
set role authenticated;
select set_config('milanac.now', '2030-04-02 12:00 Europe/Rome', false);
do $$ begin
  assert remind_attendance() = 0, 'notifiche spente: non lo raggiunge';
end $$;
-- Sabato senza eventi: nessuno da sollecitare, e il quarto d'ora non parte.
select set_config('milanac.now', '2030-04-06 12:00 Europe/Rome', false);
do $$ begin
  assert remind_attendance() is null, 'niente serata: nessuno da sollecitare';
end $$;
reset role;
do $$ begin
  assert not exists (select 1 from daily_jobs where day = '2030-04-06'), 'il giorno non si segna';
end $$;
rollback;

-- ---------------------------------------------------------------- "Non vengo più"
-- Lunedì il giocatore aveva detto di esserci. Prima delle 18:30 cambia la risposta come sempre.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select set_config('milanac.now', '2030-04-01 18:29 Europe/Rome', false);
select pg_temp.expect_error($q$select late_change('Lavoro')$q$, 'Fino alle 18:30');
select set_config('milanac.now', '2030-04-01 18:45 Europe/Rome', false);
-- Dopo le 18:30 la strada di sempre è chiusa (e "Annulla" non toglie più niente).
delete from attendance where player_id = auth.uid() and date = '2030-04-01';
do $$ begin
  assert (select status from attendance where player_id = auth.uid() and date = '2030-04-01') = 'presente',
    'dopo le 18:30 la risposta non si toglie';
end $$;
-- Prima dice che arriva più tardi: serve il motivo e un orario dopo quello di prima.
select pg_temp.expect_error($q$select late_change(null, '22:15')$q$, 'motivo del ritardo');
select pg_temp.expect_error($q$select late_change('Lavoro', '21:30')$q$, 'Eri atteso alle 21:30');
do $$ declare r attendance := late_change('  Esco tardi. ', '22:15'); begin
  assert r.status = 'ritardo' and r.arrival_time = '22:15' and r.note = 'Esco tardi.' and not r.auto and r.set_by is null,
    'la riga nuova torna all''app';
end $$;
select pg_temp.expect_error($q$select late_change('Ancora più tardi', '22:45')$q$, 'Hai già avvisato stasera');
-- Poi che non viene più: il motivo è facoltativo.
do $$ declare r attendance := late_change(); begin
  assert r.status = 'assente' and r.note is null, 'assente, senza motivo';
end $$;
select pg_temp.expect_error($q$select late_change('Di nuovo')$q$, 'già assente');
reset role;
do $$ declare nome text := (select display_name from profiles where id = '00000000-0000-0000-0000-0000000044a4'); begin
  assert (select array_agg(m.body order by m.meta->>'status' desc) from messages m join channels c on c.id = m.channel_id
          where c.slug = 'direttivo' and m.kind = 'system' and m.author_id is null
            and m.meta->>'type' = 'late_change' and m.meta->>'day' = '2030-04-01'
            and m.meta->>'member' = '00000000-0000-0000-0000-0000000044a4')
         = array[nome || ' arriva più tardi, alle 22:15: Esco tardi.', nome || ' stasera non viene più.'],
    'due messaggi in Sala Direttivo';
end $$;
-- Il Direttivo lo rimette presente: un secondo "Non vengo più" nella stessa sera no.
select pg_temp.as_user(null);
update attendance set status = 'presente', note = null
  where player_id = '00000000-0000-0000-0000-0000000044a4' and date = '2030-04-01';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select pg_temp.expect_error($q$select late_change()$q$, 'Hai già avvisato stasera');
-- Chi non aveva risposto (assente in automatico) e chi aspetta di entrare non hanno niente da dire.
reset role;
select pg_temp.as_user(null);
select attendance_tick();
insert into attendance (player_id, date, status)
  select id, '2030-04-01', 'presente' from profiles where club_role = 'pending';
do $$ begin
  assert (select count(*) from profiles where club_role = 'pending' and active) > 0, 'c''è chi aspetta';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a1');
select pg_temp.expect_error($q$select late_change()$q$, 'già assente');
reset role;
select pg_temp.as_user((select id from profiles where club_role = 'pending' and active limit 1));
set role authenticated;
select pg_temp.expect_error($q$select late_change()$q$, 'Solo chi è nel club');
do $$ begin
  assert (select count(*) from messages where meta->>'type' = 'late_change') = 0,
    'chi non è del Direttivo non legge i messaggi';
end $$;
-- Il giorno dopo si può di nuovo, fino alle 23:30.
reset role;
select pg_temp.as_user(null);
insert into attendance (player_id, date, status, note, arrival_time) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-04-02', 'ritardo', 'Studio', '22:00'),
  ('00000000-0000-0000-0000-0000000044a4', '2030-04-03', 'presente', null, '21:30'),
  ('00000000-0000-0000-0000-0000000044a4', '2030-04-06', 'presente', null, '21:30');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select set_config('milanac.now', '2030-04-02 23:31 Europe/Rome', false);
select pg_temp.expect_error($q$select late_change()$q$, 'serata è finita');
select set_config('milanac.now', '2030-04-02 23:30 Europe/Rome', false);
select late_change(repeat('x', 300));
do $$ begin
  assert (select char_length(note) from attendance where player_id = auth.uid() and date = '2030-04-02') = 200,
    'un motivo lunghissimo si accorcia';
end $$;
-- Mercoledì il club è in pausa e sabato non c'è la serata: niente da avvisare. Con una partita in
-- calendario durante la pausa sì.
reset role;
select pg_temp.as_user(null);
select set_config('milanac.now', '2030-04-01 12:00 Europe/Rome', false);
insert into club_breaks (id, starts_on, ends_on) values
  ('00000000-0000-0000-0000-0000000046b1', '2030-04-03', '2030-04-04');
insert into attendance (player_id, date, status) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-04-04', 'presente');
insert into events (type, title, starts_at, team, created_at) values
  ('torneo', 'Coppa vs Lince', '2030-04-04 21:30 Europe/Rome', 'milanac', '2030-04-01 12:00 Europe/Rome');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
select set_config('milanac.now', '2030-04-03 19:00 Europe/Rome', false);
select pg_temp.expect_error($q$select late_change()$q$, 'non c''è la serata');
select set_config('milanac.now', '2030-04-06 19:00 Europe/Rome', false);
select pg_temp.expect_error($q$select late_change()$q$, 'non c''è la serata');
select set_config('milanac.now', '2030-04-04 19:00 Europe/Rome', false);
select late_change('Influenza');
reset role;
do $$ begin
  assert pg_temp.cambi('2030-04-01') = 2 and pg_temp.cambi('2030-04-02') = 1 and pg_temp.cambi('2030-04-03') = 0
     and pg_temp.cambi('2030-04-04') = 1 and pg_temp.cambi('2030-04-06') = 0, 'un messaggio per ogni cambio vero';
  assert not has_function_privilege('anon', 'public.late_change(text, time)', 'execute')
     and has_function_privilege('authenticated', 'public.late_change(text, time)', 'execute')
     and not has_function_privilege('anon', 'public.remind_attendance()', 'execute')
     and has_function_privilege('authenticated', 'public.remind_attendance()', 'execute'),
    'solo per chi è collegato';
end $$;

-- "Annulla" del Direttivo dopo le 18:30: chi non aveva risposto torna "non ha risposto". Lo può
-- fare solo il Direttivo, solo rimettendo la riga di prima; segnare "Assente" resta una risposta.
select pg_temp.as_user(null);
insert into attendance (player_id, date, status, auto) values
  ('00000000-0000-0000-0000-0000000044a4', '2030-04-05', 'assente', true);
create function pg_temp.segna(p_status attendance_status, p_auto boolean) returns text language plpgsql as $$
declare r attendance;
begin
  -- Come l'app: l'upsert manda "auto" solo quando rimette un'assenza automatica.
  if p_auto then
    insert into attendance (player_id, date, status, auto)
    values ('00000000-0000-0000-0000-0000000044a4', '2030-04-05', p_status, true)
    on conflict (player_id, date) do update set status = excluded.status, auto = excluded.auto
    returning * into r;
  else
    insert into attendance (player_id, date, status)
    values ('00000000-0000-0000-0000-0000000044a4', '2030-04-05', p_status)
    on conflict (player_id, date) do update set status = excluded.status
    returning * into r;
  end if;
  return r.status || ' ' || r.auto || ' ' || (r.set_by is not null);
end $$;
grant execute on function pg_temp.segna(attendance_status, boolean) to authenticated;
select set_config('milanac.now', '2030-04-05 19:00 Europe/Rome', false);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert pg_temp.segna('assente', false) = 'assente false true', 'segnata sopra una automatica: risposta vera';
end $$;
reset role;
select pg_temp.as_user(null);
update attendance set auto = true, set_by = null
where player_id = '00000000-0000-0000-0000-0000000044a4' and date = '2030-04-05';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert pg_temp.segna('presente', false) = 'presente false true', 'segnato presente';
  assert pg_temp.segna('assente', true) = 'assente true false', 'annullato: di nuovo "non ha risposto"';
  assert pg_temp.segna('assente', true) = 'assente true false', 'e con "Riprova" resta così';
  assert pg_temp.segna('presente', true) = 'presente false true', 'presente non è mai automatico';
end $$;
-- Un giocatore non si dichiara "senza risposta".
select set_config('milanac.now', '2030-04-05 12:00 Europe/Rome', false);
select pg_temp.as_user('00000000-0000-0000-0000-0000000044a4');
do $$ begin
  assert pg_temp.segna('assente', true) = 'assente false false', 'la sua resta una risposta';
end $$;
reset role;

select pg_temp.as_user(null);
delete from attendance where date between '2030-04-01' and '2030-08-01';
delete from events where title = 'Coppa vs Lince' and starts_at > '2030-04-01';
delete from club_breaks where id = '00000000-0000-0000-0000-0000000046b1';
delete from messages where meta->>'type' in ('late_change', 'club_break');
delete from daily_jobs where day between '2030-04-01' and '2030-04-30';
delete from net.calls;
select set_config('milanac.now', '', false);
