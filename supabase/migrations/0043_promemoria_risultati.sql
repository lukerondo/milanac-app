-- Promemoria per non dimenticare presenze e risultati.
--  1) Presenze: oltre al promemoria delle 18:00, un'ultima chiamata alle 18:20 a chi non ha
--     ancora risposto (le risposte chiudono alle 18:30). Parte solo se il promemoria è uscito
--     almeno dieci minuti prima, così due avvisi non arrivano uno dietro l'altro (evento del
--     fine settimana messo in calendario alle 18:21).
--  2) Risultati: il lunedì e il mercoledì, le sere delle partite, alle 23:40 un messaggio
--     nella Sala Direttivo (con la notifica della chat al Direttivo) se manca il risultato
--     di stasera (una partita senza gol segnati è ancora "da giocare"): per le squadre con una partita in calendario senza risultato, oppure, senza
--     partite in calendario, se non è stato inserito nessun risultato.

-- ---------------------------------------------------------------- 1) ultima chiamata presenze
-- Come nella 0034, più l'ultima chiamata delle 18:20. Il promemoria segna anche l'ora
-- (app_now) in cui è partito.
create or replace function public.attendance_tick() returns void
language plpgsql security definer set search_path = public as $$
declare
  t timestamp := app_now() at time zone 'Europe/Rome';
  today date := t::date;
  users uuid[];
begin
  -- Sabato e domenica senza eventi non c'è la serata: niente promemoria né assenze. Il
  -- giorno non si segna, così un evento messo in calendario più tardi conta ancora.
  if not club_evening(today, array['milanac', 'futuro']) then
    return;
  end if;
  -- 18:00: promemoria a chi non ha ancora risposto per stasera (nel fine settimana solo a
  -- chi gioca nella squadra dell'evento).
  if t::time >= time '18:00' and t::time < time '18:30'
     and not exists (select 1 from daily_jobs where day = today and job = 'promemoria') then
    insert into daily_jobs (day, job, done_at) values (today, 'promemoria', app_now());
    select coalesce(array_agg(p.id), '{}') into users
    from profiles p
    where p.active and p.club_role <> 'pending'
      and club_evening(today, p.teams)
      and not exists (select 1 from attendance a where a.player_id = p.id and a.date = today);
    if cardinality(users) > 0 then
      perform notify_push(jsonb_build_object(
        'kind', 'attendance_reminder', 'day', today, 'users', to_jsonb(users)));
    end if;
  end if;
  -- 18:20: ultima chiamata a chi ancora non ha risposto.
  if t::time >= time '18:20' and t::time < time '18:30'
     and exists (select 1 from daily_jobs where day = today and job = 'promemoria'
                 and done_at <= app_now() - interval '10 minutes')
     and not exists (select 1 from daily_jobs where day = today and job = 'ultima_chiamata') then
    insert into daily_jobs (day, job, done_at) values (today, 'ultima_chiamata', app_now());
    select coalesce(array_agg(p.id), '{}') into users
    from profiles p
    where p.active and p.club_role <> 'pending'
      and club_evening(today, p.teams)
      and not exists (select 1 from attendance a where a.player_id = p.id and a.date = today);
    if cardinality(users) > 0 then
      perform notify_push(jsonb_build_object(
        'kind', 'attendance_last_call', 'day', today, 'users', to_jsonb(users)));
    end if;
  end if;
  -- 18:30: chi non ha risposto risulta assente (assenza automatica, correggibile dal Direttivo).
  -- Un evento del fine settimana messo in calendario (o spostato su oggi) dopo la scadenza
  -- non fa assenze: nessuno ha potuto rispondere.
  if t::time >= time '18:30'
     and club_evening(today, array['milanac', 'futuro'], attendance_deadline(today))
     and not exists (select 1 from daily_jobs where day = today and job = 'assenze') then
    insert into daily_jobs (day, job) values (today, 'assenze');
    with ins as (
      insert into attendance (player_id, date, status, auto)
      select p.id, today, 'assente', true
      from profiles p
      where p.active and p.club_role <> 'pending'
        and club_evening(today, p.teams, attendance_deadline(today))
        and not exists (select 1 from attendance a where a.player_id = p.id and a.date = today)
      returning player_id
    )
    select coalesce(array_agg(player_id), '{}') into users from ins;
    if cardinality(users) > 0 then
      perform notify_push(jsonb_build_object(
        'kind', 'attendance_auto_absent', 'day', today, 'users', to_jsonb(users)));
    end if;
  end if;
end $$;
revoke all on function public.attendance_tick() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2) risultati da inserire
create or replace function public.results_reminder_tick() returns void
language plpgsql security definer set search_path = public as $$
declare
  t timestamp := app_now() at time zone 'Europe/Rome';
  today date := t::date;
  ch uuid := (select id from channels where slug = 'direttivo');
  missing text[];
  giorno text := case extract(isodow from today)::int when 1 then 'lunedì' else 'mercoledì' end;
  testo text;
begin
  if extract(isodow from today) not in (1, 3) or t::time < time '23:40' or ch is null then
    return;
  end if;
  if exists (select 1 from daily_jobs where day = today and job = 'risultati') then
    return;
  end if;
  insert into daily_jobs (day, job, done_at) values (today, 'risultati', app_now());
  -- Squadre con una partita in calendario stasera e nessun risultato per stasera.
  select coalesce(array_agg(distinct e.team order by e.team), '{}') into missing
  from events e
  where e.type in ('torneo', 'amichevole') and e.team is not null
    and (e.starts_at at time zone 'Europe/Rome')::date = today
    and not exists (select 1 from matches m where m.team = e.team
                    and m.goals_for is not null and m.goals_against is not null
                    and (m.played_at at time zone 'Europe/Rome')::date = today);
  if cardinality(missing) > 0 then
    testo := 'Promemoria del ' || giorno || ': manca il risultato di stasera di '
             || (select string_agg(team_name(x), ' e ' order by x) from unnest(missing) x)
             || '. Inseritelo da Partite, scheda Risultati, con «Nuova partita».';
  elsif not exists (select 1 from matches m
                    where m.goals_for is not null and m.goals_against is not null
                    and (m.played_at at time zone 'Europe/Rome')::date = today) then
    testo := 'Promemoria del ' || giorno || ': se stasera avete giocato, inserite il risultato '
             || 'da Partite, scheda Risultati, con «Nuova partita».';
  else
    return;
  end if;
  insert into messages (channel_id, author_id, kind, body, meta)
  values (ch, null, 'system', testo,
          jsonb_build_object('type', 'results_reminder', 'day', today, 'teams', to_jsonb(missing)));
end $$;
revoke all on function public.results_reminder_tick() from public, anon, authenticated;

do $$ begin
  perform cron.schedule('promemoria-risultati', '* * * * *', 'select public.results_reminder_tick()');
end $$;
