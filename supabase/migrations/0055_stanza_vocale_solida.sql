-- Stanza vocale più solida (dicembre 2026). Nelle prove restavano in elenco persone già uscite
-- (fino a quattro minuti) e qualcuno dimenticava la stanza aperta, consumando i minuti gratuiti.
--
--  1) I segni di vita stanno in una tabella a parte, fuori dal tempo reale: l'app nuova ne dà uno
--     ogni 20 secondi senza svegliare ogni volta i telefoni di tutti. Chi sparisce (app chiusa,
--     telefono spento) esce dall'elenco dopo 75 secondi invece di tre minuti. Le app vecchie
--     continuano con il loro minuto e i loro tre minuti.
--  2) Ogni uscita ha il suo motivo, così l'app dice quello giusto: uscito da sé, segnale perso,
--     silenzio troppo lungo, rimasto solo, stanza chiusa dal Direttivo, canale non più visibile.
--  3) Regola del silenzio: chi non parla (e non tocca "Sono qui") per 20 minuti esce e deve
--     rientrare. Chi resta solo nella stanza esce dopo 10 minuti. Due minuti prima l'app avvisa.
--     I tre numeri stanno in app_config (voice_idle_minutes, voice_alone_minutes,
--     voice_warn_seconds): si cambiano senza aggiornare l'app; 0 spegne una regola.
--     Valgono solo per le app aggiornate, le uniche che sanno dire chi parla e avvisare prima.

-- ---------------------------------------------------------------- 1) segni di vita a parte
create table if not exists public.voice_presence (
  session_id uuid primary key references public.voice_sessions on delete cascade,
  beat_at timestamptz not null,             -- ultimo segno di vita
  ttl_seconds int not null default 180,     -- dopo quanto silenzio dell'app si è usciti
  active_at timestamptz,                    -- ultima volta che ha parlato o toccato "Sono qui"
                                            -- (null: app vecchia, le regole del silenzio non valgono)
  confirmed_at timestamptz                  -- ultimo "Sono qui"
);
alter table public.voice_presence enable row level security;
-- Nessuna policy e nessun permesso: la leggono e la scrivono solo le funzioni qui sotto.
revoke all on public.voice_presence from public, anon, authenticated;

alter table public.voice_sessions add column if not exists left_reason text;
do $$ begin
  alter table public.voice_sessions add constraint voice_sessions_left_reason_check
    check (left_reason is null or left_reason in ('left', 'lost', 'idle', 'alone', 'closed', 'removed'));
exception when duplicate_object then null;
end $$;

-- Chi è dentro adesso (durante l'aggiornamento) riparte dal suo ultimo segno di vita.
insert into public.voice_presence (session_id, beat_at)
select id, heartbeat_at from public.voice_sessions where left_at is null
on conflict (session_id) do nothing;

-- ---------------------------------------------------------------- 2) i numeri delle regole
insert into public.app_config (key, value) values
  ('voice_idle_minutes', '20'), ('voice_alone_minutes', '10'), ('voice_warn_seconds', '120')
on conflict (key) do nothing;

-- Un numero di app_config, tra 0 e [p_max]; [p_default] se manca o non è un numero.
create or replace function public.voice_limit(p_key text, p_default int, p_max int) returns int
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v text := (select value from app_config where key = p_key);
begin
  if v is null or v !~ '^\d{1,6}$' then return p_default; end if;
  return least(v::int, p_max);
end $$;
revoke all on function public.voice_limit(text, int, int) from public, anon, authenticated;

-- Chiude una sessione con il suo motivo; se era l'ultima, anche la stanza.
create or replace function public.voice_end(p_session uuid, p_reason text, p_at timestamptz)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare room uuid;
begin
  update voice_sessions set left_at = p_at, left_reason = p_reason
  where id = p_session and left_at is null
  returning room_id into room;
  if room is not null and not exists (
       select 1 from voice_sessions where room_id = room and left_at is null) then
    update voice_rooms set closed_at = app_now() where id = room and closed_at is null;
  end if;
end $$;
revoke all on function public.voice_end(uuid, text, timestamptz) from public, anon, authenticated;

-- Da quando si è soli nella stanza: dall'ingresso, dall'ultima uscita di un altro o
-- dall'ultimo "Sono qui", il più recente. Null se c'è qualcun altro.
create or replace function public.voice_alone_since(p_session uuid) returns timestamptz
language sql stable security definer set search_path = public, pg_temp as $$
  select case when exists (
           select 1 from voice_sessions o
           where o.room_id = s.room_id and o.id <> s.id and o.left_at is null) then null
         else greatest(
           s.joined_at,
           coalesce(p.confirmed_at, s.joined_at),
           coalesce((select max(o.left_at) from voice_sessions o
                     where o.room_id = s.room_id and o.id <> s.id), s.joined_at))
         end
  from voice_sessions s
  left join voice_presence p on p.session_id = s.id
  where s.id = p_session
$$;
revoke all on function public.voice_alone_since(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3) entrare, uscire, chiudere
-- Come nella 0023; in più apre il segno di vita della sessione.
create or replace function public.join_voice_room(p_room uuid, p_agora_uid bigint default null)
returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch uuid;
  sess uuid;
  other uuid;
  v_uid bigint := agora_uid_for(auth.uid());
begin
  select channel_id into ch from voice_rooms where id = p_room and closed_at is null;
  if ch is null or auth.uid() is null or not can_see_channel(ch) then
    raise exception 'Stanza chiusa o non disponibile';
  end if;
  for other in select id from voice_sessions
               where user_id = auth.uid() and left_at is null and room_id <> p_room loop
    perform leave_voice_room(other);
  end loop;
  select id into sess from voice_sessions
  where room_id = p_room and user_id = auth.uid() and left_at is null;
  if sess is null then
    if voice_minutes_used() >= 10000 then
      raise exception 'I 10.000 minuti gratuiti del mese sono finiti: la stanza vocale riapre il primo del mese';
    end if;
    insert into voice_sessions (room_id, user_id, agora_uid, joined_at, heartbeat_at)
    values (p_room, auth.uid(), v_uid, app_now(), app_now()) returning id into sess;
  else
    update voice_sessions set agora_uid = v_uid where id = sess and agora_uid is distinct from v_uid;
  end if;
  insert into voice_presence (session_id, beat_at) values (sess, app_now())
  on conflict (session_id) do update set beat_at = excluded.beat_at;
  return sess;
end $$;
revoke all on function public.join_voice_room(uuid, bigint) from public, anon;
grant execute on function public.join_voice_room(uuid, bigint) to authenticated;

create or replace function public.leave_voice_room(p_session uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from voice_sessions where id = p_session and user_id = auth.uid()) then
    perform voice_end(p_session, 'left', app_now());
  end if;
end $$;
revoke all on function public.leave_voice_room(uuid) from public, anon;
grant execute on function public.leave_voice_room(uuid) to authenticated;

-- Il Direttivo chiude la stanza per tutti (era della 0026): ora con il motivo.
create or replace function public.close_voice_room(p_room uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può chiudere la stanza per tutti';
  end if;
  if not exists (select 1 from voice_rooms where id = p_room) then
    raise exception 'Stanza non trovata';
  end if;
  update voice_sessions set left_at = app_now(), left_reason = 'closed'
  where room_id = p_room and left_at is null;
  update voice_rooms set closed_at = app_now() where id = p_room and closed_at is null;
end $$;
revoke all on function public.close_voice_room(uuid) from public, anon;
grant execute on function public.close_voice_room(uuid) to authenticated;

-- ---------------------------------------------------------------- 4) segni di vita
-- App vecchie (era della 0051): ogni minuto, tre minuti di tolleranza, nessuna regola del
-- silenzio. Il segno di vita non tocca più la riga della sessione, salvo il microfono.
create or replace function public.voice_heartbeat(p_session uuid, p_muted boolean default false)
returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not exists (
       select 1 from voice_sessions s
       where s.id = p_session and s.user_id = auth.uid() and s.left_at is null
         and exists (select 1 from voice_rooms r
                     where r.id = s.room_id and can_see_channel(r.channel_id))) then
    return false;
  end if;
  insert into voice_presence (session_id, beat_at) values (p_session, app_now())
  on conflict (session_id) do update set beat_at = excluded.beat_at;
  update voice_sessions set muted = p_muted where id = p_session and muted is distinct from p_muted;
  return true;
end $$;
revoke all on function public.voice_heartbeat(uuid, boolean) from public, anon;
grant execute on function public.voice_heartbeat(uuid, boolean) to authenticated;

-- App nuove, ogni 20 secondi. [p_spoke]: ha parlato dall'ultimo segno di vita; [p_confirm]: ha
-- toccato "Sono qui". Risponde con lo stato della sessione:
--   ok       ancora dentro; idle_in e alone_in dicono fra quanti secondi si esce per silenzio
--            o perché soli (null: la regola non vale adesso), warn da quanti secondi avvisare
--   lost     chiusa per mancanza di segnale: l'app, se l'audio va ancora, rientra da sola
--   idle, alone, closed, removed, left   chiusa per quel motivo: l'app esce e lo dice
--   gone     sessione mai esistita o di un altro
create or replace function public.voice_beat(
  p_session uuid, p_muted boolean default false,
  p_spoke boolean default false, p_confirm boolean default false)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s voice_sessions;
  p voice_presence;
  v_now timestamptz := app_now();
  idle int := voice_limit('voice_idle_minutes', 20, 1440);
  alone int := voice_limit('voice_alone_minutes', 10, 1440);
  warn int := voice_limit('voice_warn_seconds', 120, 600);
  since timestamptz;
  idle_in int;
  alone_in int;
begin
  select * into s from voice_sessions where id = p_session and user_id = auth.uid();
  if not found then return jsonb_build_object('state', 'gone'); end if;
  if s.left_at is not null then
    return jsonb_build_object('state', coalesce(s.left_reason, 'lost'),
                              'idle_minutes', idle, 'alone_minutes', alone);
  end if;
  if not exists (select 1 from voice_rooms r
                 where r.id = s.room_id and can_see_channel(r.channel_id)) then
    perform voice_end(s.id, 'removed', v_now);
    return jsonb_build_object('state', 'removed');
  end if;
  insert into voice_presence (session_id, beat_at, ttl_seconds, active_at, confirmed_at)
  values (s.id, v_now, 75, v_now, case when p_confirm then v_now end)
  on conflict (session_id) do update set
    beat_at = v_now, ttl_seconds = 75,
    active_at = case when p_spoke or p_confirm or voice_presence.active_at is null
                     then v_now else voice_presence.active_at end,
    confirmed_at = case when p_confirm then v_now else voice_presence.confirmed_at end
  returning * into p;
  update voice_sessions set muted = p_muted where id = s.id and muted is distinct from p_muted;

  if idle > 0 then
    idle_in := greatest(0, idle * 60 - extract(epoch from v_now - p.active_at)::int);
    if idle_in = 0 then
      perform voice_end(s.id, 'idle', v_now);
      return jsonb_build_object('state', 'idle', 'idle_minutes', idle, 'alone_minutes', alone);
    end if;
  end if;
  if alone > 0 then
    since := voice_alone_since(s.id);
    if since is not null then
      alone_in := greatest(0, alone * 60 - extract(epoch from v_now - since)::int);
      if alone_in = 0 then
        perform voice_end(s.id, 'alone', v_now);
        return jsonb_build_object('state', 'alone', 'idle_minutes', idle, 'alone_minutes', alone);
      end if;
    end if;
  end if;
  return jsonb_build_object('state', 'ok', 'idle_in', idle_in, 'alone_in', alone_in,
                            'warn', warn, 'idle_minutes', idle, 'alone_minutes', alone);
end $$;
revoke all on function public.voice_beat(uuid, boolean, boolean, boolean) from public, anon;
grant execute on function public.voice_beat(uuid, boolean, boolean, boolean) to authenticated;

-- ---------------------------------------------------------------- 5) il controllo di ogni minuto
-- Chi non dà segni di vita è uscito (con l'ora dell'ultimo segno: i minuti non si gonfiano);
-- chi tace o resta solo troppo a lungo esce (rete di sicurezza: di solito se ne accorge prima
-- il suo segno di vita); le stanze vuote si chiudono.
create or replace function public.voice_tick() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_now timestamptz := app_now();
  idle int := voice_limit('voice_idle_minutes', 20, 1440);
  alone int := voice_limit('voice_alone_minutes', 10, 1440);
  r record;
begin
  for r in
    select s.id, coalesce(p.beat_at, s.heartbeat_at) as beat_at
    from voice_sessions s left join voice_presence p on p.session_id = s.id
    where s.left_at is null
      and coalesce(p.beat_at, s.heartbeat_at)
          < v_now - make_interval(secs => coalesce(p.ttl_seconds, 180))
  loop
    perform voice_end(r.id, 'lost', r.beat_at);
  end loop;
  if idle > 0 then
    for r in
      select s.id from voice_sessions s join voice_presence p on p.session_id = s.id
      where s.left_at is null and p.active_at is not null
        and p.active_at < v_now - make_interval(mins => idle)
    loop
      perform voice_end(r.id, 'idle', v_now);
    end loop;
  end if;
  if alone > 0 then
    for r in
      select s.id from voice_sessions s join voice_presence p on p.session_id = s.id
      where s.left_at is null and p.active_at is not null
        and voice_alone_since(s.id) < v_now - make_interval(mins => alone)
    loop
      perform voice_end(r.id, 'alone', v_now);
    end loop;
  end if;
  update voice_rooms r2 set closed_at = v_now
  where r2.closed_at is null
    and r2.opened_at < v_now - interval '2 minutes'
    and not exists (select 1 from voice_sessions s where s.room_id = r2.id and s.left_at is null);
  -- I segni di vita delle sessioni finite non servono più.
  delete from voice_presence p using voice_sessions s
  where s.id = p.session_id and s.left_at is not null;
end $$;
revoke all on function public.voice_tick() from public, anon, authenticated;
