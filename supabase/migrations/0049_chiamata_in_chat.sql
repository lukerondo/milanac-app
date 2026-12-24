-- "Chiama in lobby" si vede anche in chat (dicembre 2026): oltre alla notifica, un messaggio
-- automatico nel canale della squadra. Chi ha le notifiche spente lo trova aprendo l'app.

-- Come nella 0031, più il messaggio `lobby_call` (già in SYSTEM_PUSHES: non suona una seconda
-- volta). Firma uguale: la chiamano anche le app già installate.
create or replace function public.call_to_lobby(p_event uuid) returns timestamptz
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  now_ timestamptz := app_now();
  e record;
  sent timestamptz;
  ch uuid;
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo chiama la squadra in lobby';
  end if;
  select id, type, title, starts_at, team, party_code into e
  from events where id = p_event for update;
  if not found or e.type not in ('torneo', 'amichevole') then
    raise exception 'Partita non trovata';
  end if;
  if now_ < e.starts_at - interval '2 hours' or now_ > e.starts_at + interval '2 hours' then
    raise exception 'Si chiama la squadra solo nelle ore della partita';
  end if;
  if exists (select 1 from event_reminders
             where event_id = p_event and kind = 'chiamata'
               and sent_at > now_ - interval '3 minutes') then
    raise exception 'La squadra è stata chiamata da poco: riprova tra qualche minuto';
  end if;
  insert into event_reminders (event_id, kind, starts_at, sent_at, sent_by)
  values (p_event, 'chiamata', e.starts_at, now_, auth.uid())
  returning sent_at into sent;
  perform notify_push(jsonb_build_object('kind', 'match_reminder', 'id', p_event, 'when', 'chiamata'));
  -- Una partita di tutto il club (o una squadra senza canale) va in Comunicazioni.
  select id into ch from channels where slug = coalesce(e.team, 'comunicazioni');
  if ch is null then
    select id into ch from channels where slug = 'comunicazioni';
  end if;
  if ch is not null then
    insert into messages (channel_id, author_id, kind, body, meta)
    values (ch, auth.uid(), 'system',
            left('Tutti in lobby! ' || e.title || ', ore '
                 || to_char(e.starts_at at time zone 'Europe/Rome', 'HH24:MI')
                 || coalesce('. Party: ' || nullif(btrim(e.party_code), ''), ''), 2000),
            jsonb_build_object('type', 'lobby_call', 'event', p_event));
  end if;
  return sent;
end $$;
revoke all on function public.call_to_lobby(uuid) from public, anon;
grant execute on function public.call_to_lobby(uuid) to authenticated;
