-- Pause del club (dicembre 2026). Finora dal lunedì al venerdì c'era sempre la serata: a
-- Natale, a Ferragosto o in una settimana di stop partivano i promemoria e alle 18:30 chi
-- non aveva risposto risultava assente. Adesso il Direttivo mette in pausa uno o più giorni
-- (tutto il club o una squadra sola):
--  - in quei giorni non c'è l'allenamento: niente promemoria, assenze automatiche né
--    promemoria dei risultati;
--  - un evento messo in calendario vale comunque (una partita durante la pausa si gioca);
--  - chi è in tutte e due le squadre salta la serata solo se sono ferme tutte e due;
--  - una pausa decisa in ritardo toglie le assenze automatiche già segnate in quei giorni;
--  - il club lo sa da un messaggio in Comunicazioni (nel canale della squadra, se la pausa
--    è di una squadra sola).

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
              then 'Niente serata ' || italian_day(b.starts_on)
              else 'Pausa da ' || italian_day(b.starts_on) || ' a ' || italian_day(b.ends_on)
         end
      || case when b.team is null then '' else ' per ' || team_name(b.team) end
      || case when btrim(b.reason) = '' then '' else ' (' || btrim(b.reason) || ')' end
$$;

create or replace function public.on_club_break() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  b club_breaks := case when tg_op = 'DELETE' then old else new end;
  oggi date := (app_now() at time zone 'Europe/Rome')::date;
  ch uuid;
  testo text;
begin
  if tg_op <> 'DELETE' then
    -- Le assenze automatiche di quei giorni, per chi la serata non ce l'aveva più. Le
    -- risposte date da un giocatore o scritte dal Direttivo restano.
    delete from attendance a using profiles p
    where p.id = a.player_id and a.auto
      and a.date between new.starts_on and new.ends_on
      and not club_evening(a.date, p.teams);
  end if;
  -- L'avviso al club: solo se la pausa riguarda ancora oggi o i prossimi giorni, e non se
  -- cambia soltanto chi l'ha scritta.
  if b.ends_on < oggi or (tg_op = 'UPDATE' and club_break_text(new) = club_break_text(old)) then
    return null;
  end if;
  select id into ch from channels where slug = coalesce(b.team, 'comunicazioni');
  if ch is null then
    select id into ch from channels where slug = 'comunicazioni';
  end if;
  if ch is null then return null; end if;
  testo := case tg_op
    when 'DELETE' then 'Pausa annullata: ' || lower(left(club_break_text(b), 1))
                       || substr(club_break_text(b), 2) || ' non vale più, si gioca come sempre.'
    else club_break_text(b)
         || ': niente allenamento né presenze da segnare. Le partite in calendario restano.'
  end;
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
