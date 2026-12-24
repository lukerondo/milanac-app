-- Pause del club (dicembre 2026). Finora dal lunedì al venerdì c'era sempre la serata: a
-- Natale, a Ferragosto o in una settimana di stop partivano i promemoria e alle 18:30 chi
-- non aveva risposto risultava assente. Adesso il Direttivo mette in pausa uno o più giorni
-- (tutto il club o una squadra sola):
--  - in quei giorni non c'è l'allenamento: niente promemoria, assenze automatiche né
--    promemoria dei risultati;
--  - un evento messo in calendario vale comunque (una partita durante la pausa si gioca);
--  - chi è in tutte e due le squadre salta la serata solo se sono ferme tutte e due;
--  - le risposte già date per quei giorni si cancellano quando il giorno si chiude, a fine
--    serata: non si è giocato, quindi nelle statistiche non contano. Vale anche per una pausa
--    decisa in ritardo, con le assenze automatiche già segnate;
--  - una pausa tolta la sera stessa non fa risultare assente chi non poteva rispondere;
--  - il club lo sa da un messaggio in Comunicazioni (nel canale della squadra, se la pausa
--    è sempre stata di una squadra sola).

-- ---------------------------------------------------------------- 1) le pause
create table if not exists public.club_breaks (
  id uuid primary key default gen_random_uuid(),
  starts_on date not null,
  ends_on date not null,
  -- null = tutto il club.
  team text check (team in ('milanac', 'futuro')),
  -- "Natale", "Ferragosto": facoltativo.
  reason text not null default '' check (char_length(reason) <= 40),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint club_breaks_giorni check (ends_on >= starts_on and ends_on - starts_on < 100)
);
create index if not exists club_breaks_giorni_idx on public.club_breaks (ends_on, starts_on);

alter table public.club_breaks enable row level security;
drop policy if exists "lettura membri" on public.club_breaks;
create policy "lettura membri" on public.club_breaks for select using (is_member());
drop policy if exists "scrittura direttivo" on public.club_breaks;
create policy "scrittura direttivo" on public.club_breaks for all
  using (is_direttivo()) with check (is_direttivo());
-- Dal 30 ottobre 2026 Supabase non dà più da sé i permessi sulle tabelle nuove.
grant select, insert, update, delete on public.club_breaks to authenticated;
grant all on public.club_breaks to service_role;
-- Anche per le due tabelle nate dopo quella data: le usano notify e i ritagli delle foto, e
-- ognuno toglie le proprie iscrizioni alle notifiche del browser.
grant all on public.web_push_subscriptions, public.cutout_failures to service_role;
grant select, delete on public.web_push_subscriptions to authenticated;

-- ---------------------------------------------------------------- 2) serata sì o no
-- Il giorno p_day sono ferme tutte le squadre di p_teams?
create or replace function public.club_on_break(p_day date, p_teams text[]) returns boolean
language sql stable set search_path = public as $$
  select exists (select 1 from club_breaks b
                 where p_day between b.starts_on and b.ends_on and b.team is null)
      or (cardinality(p_teams) > 0
          and not exists (
            select 1 from unnest(p_teams) t
            where not exists (select 1 from club_breaks b
                              where p_day between b.starts_on and b.ends_on and b.team = t)))
$$;

-- Come nella 0034, ma l'allenamento dal lunedì al venerdì salta durante una pausa.
create or replace function public.club_evening(p_day date, p_teams text[],
                                               p_before timestamptz default null)
returns boolean
language sql stable set search_path = public as $$
  select (extract(isodow from p_day) between 1 and 5 and not club_on_break(p_day, p_teams))
      or exists (select 1 from events e
                 where e.type <> 'riunione'
                   and (e.starts_at at time zone 'Europe/Rome')::date = p_day
                   and (e.team is null or e.team = any(p_teams))
                   and (p_before is null or e.scheduled_at < p_before))
$$;

-- ---------------------------------------------------------------- 3) pausa salvata
-- "giovedì 24 dicembre" (i nomi dei giorni non dipendono dalla lingua del server).
create or replace function public.italian_day(p_day date) returns text
language sql immutable as $$
  select (array['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'])
           [extract(isodow from p_day)::int]
      || ' ' || case extract(day from p_day)::int when 1 then '1°'
                else extract(day from p_day)::int::text end || ' '
      || (array['gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio', 'agosto',
                'settembre', 'ottobre', 'novembre', 'dicembre'])[extract(month from p_day)::int]
$$;

create or replace function public.club_break_text(b club_breaks) returns text
language sql stable set search_path = public as $$
  select case when b.starts_on = b.ends_on
              then 'niente serata ' || italian_day(b.starts_on)
              else 'pausa da ' || italian_day(b.starts_on) || ' a ' || italian_day(b.ends_on)
         end
      || case when b.team is null then '' else ' per ' || team_name(b.team) end
      || case when btrim(b.reason) = '' then '' else ' (' || btrim(b.reason) || ')' end
$$;

-- Le risposte di chi, in quei giorni, era in pausa e non aveva la serata.
create or replace function public.clear_break_answers(p_from date, p_to date) returns void
language sql security definer set search_path = public as $$
  delete from attendance a using profiles p
  where p.id = a.player_id and a.date between p_from and p_to
    and club_on_break(a.date, p.teams) and not club_evening(a.date, p.teams)
$$;
revoke all on function public.clear_break_answers(date, date) from public, anon, authenticated;

create or replace function public.on_club_break() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  b club_breaks := case when tg_op = 'DELETE' then old else new end;
  t timestamp := app_now() at time zone 'Europe/Rome';
  oggi date := t::date;
  -- Oggi si chiude a fine serata (attendance_tick): una pausa messa per sbaglio e tolta subito
  -- non fa perdere le risposte.
  chiuso date := case when t::time >= time '23:30' then oggi else oggi - 1 end;
  prima text[] := case when tg_op = 'INSERT' then null when old.team is null then array['milanac', 'futuro']
                       else array[old.team] end;
  si_gioca boolean;
  altre_pause boolean;
  ch uuid;
  testo text;
begin
  -- Le risposte dei giorni già chiusi finiti in pausa adesso. Solo i giorni aggiunti: chi quel
  -- giorno ha giocato e poi ha cambiato squadra non perde una presenza vera se la pausa si
  -- allunga, cambia motivo o resta senza chi l'aveva scritta.
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and old.team is not null and new.team is distinct from old.team) then
    perform clear_break_answers(new.starts_on, least(new.ends_on, chiuso));
  elsif tg_op = 'UPDATE' then
    perform clear_break_answers(new.starts_on, least(new.ends_on, chiuso, old.starts_on - 1));
    perform clear_break_answers(greatest(new.starts_on, old.ends_on + 1), least(new.ends_on, chiuso));
  end if;
  -- Oggi era in pausa e adesso si gioca, ma dopo le 18:00 non c'è più il tempo di rispondere:
  -- stasera chi era fermo non ha assenze automatiche (nemmeno chi gioca in tutte e due le squadre,
  -- se era ferma anche l'altra). Una pausa messa dopo le 18:00 e tolta prima dell'ultima chiamata
  -- (18:20) non conta: il promemoria era già partito.
  if tg_op <> 'INSERT' and t::time >= time '18:00' and oggi between old.starts_on and old.ends_on
     and (t::time >= time '18:20' or old.created_at < (oggi + time '18:00') at time zone 'Europe/Rome')
     and exists (select 1 from unnest(prima) s where not club_on_break(oggi, array[s])) then
    insert into daily_jobs (day, job, done_at)
    select oggi, 'senza_assenze_' || s, app_now() from unnest(array['milanac', 'futuro']) s
    where s = any(prima) or club_on_break(oggi, array[s])
    on conflict do nothing;
  end if;

  -- L'avviso al club: solo se cambiano i giorni o la squadra, per oggi o per i prossimi giorni.
  if greatest(b.ends_on, case when tg_op = 'UPDATE' then old.ends_on end) < oggi
     or (tg_op = 'UPDATE' and (new.starts_on, new.ends_on, new.team)
                              is not distinct from (old.starts_on, old.ends_on, old.team)) then
    return null;
  end if;
  if tg_op = 'DELETE' or new.ends_on < oggi then
    -- Tolta, o finita prima. Un'altra pausa può coprire ancora quei giorni: «si gioca come
    -- sempre» sarebbe falso.
    select bool_or(not club_on_break(g::date, array[s])), bool_or(club_on_break(g::date, array[s]))
      into si_gioca, altre_pause
    from generate_series(greatest(old.starts_on, oggi), old.ends_on, interval '1 day') g, unnest(prima) s;
    if not coalesce(si_gioca, false) then return null; end if;
    testo := case when tg_op = 'DELETE' then 'Pausa annullata: ' || club_break_text(old) || ' non vale più'
        else 'Pausa' || case when old.team is null then '' else ' per ' || team_name(old.team) end
             || ' finita ' || italian_day(new.ends_on) end
      || case when altre_pause then '. Restano le altre pause in calendario.'
              when tg_op = 'DELETE' then ', si gioca come sempre.'
              else ': da oggi si gioca come sempre.' end;
  elsif tg_op = 'UPDATE' then
    -- Adesso e prima: chi torna a giocare lo deve leggere. La novità per prima, perché sul
    -- telefono la notifica taglia i testi lunghi.
    testo := 'Pausa cambiata: ' || club_break_text(new) || '. Prima era: ' || club_break_text(old) || '.';
  else
    testo := upper(left(club_break_text(new), 1)) || substr(club_break_text(new), 2)
      || ': niente allenamento né presenze da segnare, tranne per gli eventi in calendario.';
  end if;
  -- Se cambia la squadra lo devono sapere tutte e due.
  select id into ch from channels
  where slug = case when tg_op = 'UPDATE' and new.team is distinct from old.team then 'comunicazioni'
                    else coalesce(b.team, 'comunicazioni') end;
  if ch is null then
    select id into ch from channels where slug = 'comunicazioni';
  end if;
  if ch is null then return null; end if;
  insert into messages (channel_id, author_id, kind, body, meta)
  values (ch, auth.uid(), 'system', left(testo, 2000),
          jsonb_build_object('type', 'club_break', 'day', b.starts_on, 'removed', tg_op = 'DELETE'));
  return null;
end $$;
revoke all on function public.on_club_break() from public, anon, authenticated;
drop trigger if exists on_club_break on public.club_breaks;
create trigger on_club_break after insert or update or delete on public.club_breaks
  for each row execute function public.on_club_break();

-- Una data sbagliata nel passato cancellerebbe mesi di assenze: al massimo due settimane fa.
create or replace function public.club_break_before_write() returns trigger
language plpgsql set search_path = public as $$
begin
  new.reason := btrim(new.reason);
  if new.starts_on < (app_now() at time zone 'Europe/Rome')::date - 14
     and (tg_op = 'INSERT' or new.starts_on is distinct from old.starts_on) then
    raise exception 'Una pausa può iniziare al massimo due settimane fa';
  end if;
  return new;
end $$;
drop trigger if exists club_break_before_write on public.club_breaks;
create trigger club_break_before_write before insert or update on public.club_breaks
  for each row execute function public.club_break_before_write();

do $$ begin
  alter publication supabase_realtime add table public.club_breaks;
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------- 4) promemoria dei risultati
-- Come nella 0043, ma durante una pausa, senza partite in calendario, non chiede niente.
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
  if not club_evening(today, array['milanac', 'futuro']) then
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

-- ---------------------------------------------------------------- 5) presenze
-- Come nella 0043, più la chiusura dei giorni di pausa.
create or replace function public.attendance_tick() returns void
language plpgsql security definer set search_path = public as $$
declare
  t timestamp := app_now() at time zone 'Europe/Rome';
  today date := t::date;
  users uuid[];
  -- Squadre che stasera erano in pausa fino a poco fa (on_club_break): niente assenze.
  senza text[] := array(select substr(job, 15) from daily_jobs
                        where day = today and job in ('senza_assenze_milanac', 'senza_assenze_futuro'));
begin
  -- Un giorno di pausa si chiude a fine serata, senza risposte.
  if t::time >= time '23:30'
     and exists (select 1 from club_breaks where today between starts_on and ends_on) then
    perform clear_break_answers(today, today);
  end if;
  -- Sabato e domenica senza eventi, o in pausa, non c'è la serata: niente promemoria né
  -- assenze. Il giorno non si segna, così un evento messo in calendario più tardi conta ancora.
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
        and not (p.teams <@ senza and (cardinality(p.teams) > 0 or cardinality(senza) = 2))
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
