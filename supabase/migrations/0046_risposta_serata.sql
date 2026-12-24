-- La risposta per la serata (dicembre 2026): un giocatore risponde al massimo per i prossimi 62
-- giorni; dopo le 18:30 avvisa da solo che non viene più, o che arriva più tardi, e la Sala
-- Direttivo lo sa subito; il Direttivo sollecita con un tocco chi non ha ancora risposto.

-- ---------------------------------------------------------------- 1) fin quando si risponde
-- Senza un limite un solo account poteva scrivere una risposta per ogni giorno dei prossimi
-- decenni: il server manda al massimo 1.000 righe per volta e quelle di stasera restavano fuori,
-- per tutti. Le righe già scritte restano (si possono ancora togliere) e il Direttivo non ha limiti.
drop policy if exists "proprie presenze" on public.attendance;
create policy "proprie presenze" on public.attendance for all
  using (player_id = auth.uid() and is_member() and attendance_open(attendance.date))
  with check (player_id = auth.uid() and is_member() and attendance_open(attendance.date)
              and attendance.date <= (app_now() at time zone 'Europe/Rome')::date + 62);

-- "Annulla" del Direttivo, dopo le 18:30, su chi non aveva risposto: l'app rimette la riga di
-- prima con auto = true e deve tornare "non ha risposto", non "assente per mano del Direttivo".
-- Anche due volte, se con la rete debole tocca "Riprova". Segnando invece "Assente" sopra
-- un'assenza automatica l'app non manda auto, e quella resta una risposta vera: per distinguerle
-- si guarda la riga mandata dall'app, che in un upsert passa prima di qui come INSERT.
create or replace function public.attendance_before_write() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    perform set_config('milanac.auto', new.auto::text, true);
  end if;
  new.auto := new.auto and (
    auth.uid() is null
    or new.status = 'assente' and is_direttivo()
       and (tg_op = 'INSERT' or not old.auto
            or coalesce(current_setting('milanac.auto', true) = 'true', false)));
  new.set_by := case when auth.uid() is not null and auth.uid() <> new.player_id and not new.auto
                     then auth.uid() end;
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------- 2) "Non vengo più"
-- Dalle 18:30 alle 23:30 chi aveva detto di esserci cambia la risposta di stasera: assente, con
-- il motivo facoltativo, oppure in ritardo con un orario più tardi (p_arrival) e il motivo. In
-- Sala Direttivo arriva un messaggio. Una volta per sera ciascuno; chi risulta già assente non
-- ha niente da dire.
create or replace function public.late_change(p_note text default null, p_arrival time default null)
returns attendance
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  t timestamp := app_now() at time zone 'Europe/Rome';
  oggi date := t::date;
  motivo text := nullif(btrim(left(p_note, 200)), '');
  nuovo attendance_status := case when p_arrival is null then 'assente' else 'ritardo' end;
  ch uuid := (select id from channels where slug = 'direttivo');
  io profiles;
  r attendance;
begin
  if not is_member() then
    raise exception 'Solo chi è nel club può cambiare la sua presenza';
  end if;
  if t::time < time '18:30' then
    raise exception 'Fino alle 18:30 puoi cambiare la tua risposta come sempre';
  end if;
  if t::time > time '23:30' then
    raise exception 'La serata è finita: per correggere la presenza scrivi al Direttivo';
  end if;
  select * into io from profiles where id = auth.uid();
  if not club_evening(oggi, io.teams) then
    raise exception 'Stasera non c''è la serata';
  end if;
  -- La riga resta ferma fino in fondo: due tocchi insieme non scrivono due messaggi.
  select * into r from attendance where player_id = io.id and date = oggi for update;
  if r.id is null or r.status = 'assente' then
    raise exception 'Stasera risulti già assente: non serve avvisare';
  end if;
  if exists (select 1 from messages m
             where m.channel_id = ch and m.meta->>'type' = 'late_change'
               and m.meta->>'member' = io.id::text and m.meta->>'day' = oggi::text
               and m.meta->>'status' = nuovo::text) then
    raise exception 'Hai già avvisato stasera: se cambia ancora, scrivilo in chat';
  end if;
  if nuovo = 'ritardo' then
    if motivo is null then
      raise exception 'Scrivi il motivo del ritardo';
    end if;
    if p_arrival <= r.arrival_time then
      raise exception 'Eri atteso alle %: scegli un orario più tardi', left(r.arrival_time::text, 5);
    end if;
  end if;
  update attendance
  set status = nuovo, note = motivo, arrival_time = coalesce(p_arrival, arrival_time)
  where id = r.id
  returning * into r;
  if ch is not null then
    insert into messages (channel_id, author_id, kind, body, meta)
    values (ch, null, 'system',
            io.display_name
            || case when nuovo = 'assente' then ' stasera non viene più'
                    else ' arriva più tardi, alle ' || left(p_arrival::text, 5) end
            || coalesce(': ' || rtrim(motivo, '. '), '') || '.',
            jsonb_build_object('type', 'late_change', 'member', io.id, 'day', oggi, 'status', nuovo));
  end if;
  return r;
end $$;
revoke all on function public.late_change(text, time) from public, anon;
grant execute on function public.late_change(text, time) to authenticated;

-- ---------------------------------------------------------------- 3) sollecitare chi manca
-- Il promemoria delle 18:00, quando lo decide il Direttivo: a chi stasera ha la serata e non ha
-- ancora risposto, al massimo uno ogni quarto d'ora per tutto il Direttivo. Torna a quanti arriva
-- davvero una notifica, così l'app dice la verità; null se hanno già risposto tutti.
create or replace function public.remind_attendance() returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  t timestamp := app_now() at time zone 'Europe/Rome';
  oggi date := t::date;
  chi uuid[];
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può sollecitare chi manca';
  end if;
  if t::time >= time '18:30' then
    raise exception 'Le risposte per stasera si sono chiuse alle 18:30';
  end if;
  select coalesce(array_agg(p.id), '{}') into chi
  from profiles p
  where p.active and p.club_role <> 'pending'
    and club_evening(oggi, p.teams)
    and not exists (select 1 from attendance a where a.player_id = p.id and a.date = oggi);
  if cardinality(chi) = 0 then
    return null;
  end if;
  insert into daily_jobs (day, job, done_at) values (oggi, 'sollecito', app_now())
  on conflict (day, job) do update set done_at = excluded.done_at
    where daily_jobs.done_at <= app_now() - interval '15 minutes';
  if not found then
    raise exception 'Il Direttivo ha già sollecitato da poco: aspetta un quarto d''ora';
  end if;
  perform notify_push(jsonb_build_object(
    'kind', 'attendance_reminder', 'day', oggi, 'users', to_jsonb(chi)));
  return (select count(*) from profiles p
          where p.id = any(chi) and p.notify_prefs->>'presenze' is distinct from 'false'
            and (exists (select 1 from device_tokens d where d.user_id = p.id)
                 or exists (select 1 from web_push_subscriptions w where w.user_id = p.id)));
end $$;
revoke all on function public.remind_attendance() from public, anon;
grant execute on function public.remind_attendance() to authenticated;
