-- Difese, cancellazioni e pulizie (dicembre 2026), prima di pubblicare l'app negli store:
--  - cancellare l'account cancella davvero: anche i messaggi scritti in chat, con foto e vocali,
--    e i messaggi automatici con il nome. Prima restavano, e nella Sala Direttivo restavano
--    nome e cognome veri anche di chi era stato rifiutato;
--  - ogni notte se ne va chi non ha mai finito l'iscrizione, dopo 30 giorni;
--  - chi ha solo fatto l'accesso, o è sospeso, non può più riempire lo spazio del club;
--  - un messaggio ha la data del server, un tipo che può scrivere una persona e un ritmo umano;
--  - un estraneo che sbaglia apposta la password del club non chiude le iscrizioni a tutti.

-- ---------------------------------------------------------------- 1) cancellare l'account
-- Senza questi indici, cancellando chi ha scritto molto, per ogni messaggio tolto si
-- rileggerebbe tutta la chat.
create index if not exists messages_author_idx on public.messages (author_id);
create index if not exists messages_reply_to_idx on public.messages (reply_to) where reply_to is not null;

-- Tutto quello che una persona ha lasciato, da qualunque stato (iscrizione a metà, in attesa,
-- sospesa, membro). Restano i contenuti del club: eventi, risultati e formazioni perdono solo
-- l'autore (le chiavi esterne lo mettono a null).
create or replace function public.erase_account(p_user uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- I file li toglie dallo Storage la funzione notify: in coda vanno le sue due cartelle
  -- intere, quindi anche gli allegati rimasti senza messaggio.
  insert into storage_cleanup (bucket, path)
  select o.bucket_id, o.name from storage.objects o
  where o.bucket_id in ('avatars', 'chat') and (storage.foldername(o.name))[1] = p_user::text
  on conflict do nothing;
  -- Solo quelli scritti da una persona: formazioni, carte speciali e pause hanno come autore
  -- chi le ha pubblicate, ma sono messaggi del club.
  delete from messages
  where (author_id = p_user and kind = 'user')
     or (kind = 'system' and meta->>'member' = p_user::text);
  update messages set meta = meta #- array['reactions', p_user::text]
  where meta->'reactions' ? p_user::text;
  delete from cutout_failures where avatar_path like p_user::text || '/%';
  delete from auth.users where id = p_user;
end $$;
revoke all on function public.erase_account(uuid) from public, anon, authenticated;

-- Il proprio. L'ultimo del Direttivo deve prima nominarne un altro (0026).
create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  if exists (select 1 from profiles where id = uid and club_role = 'direttivo' and active)
     and not exists (select 1 from profiles
                     where id <> uid and club_role = 'direttivo' and active) then
    raise exception 'Sei l''ultimo membro del Direttivo: prima nomina un altro Direttivo dalla Rosa';
  end if;
  perform erase_account(uid);
  -- I file spariscono subito, senza aspettare la pulizia della notte.
  perform notify_push(jsonb_build_object('kind', 'cleanup'));
end $$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- Quello di un altro (solo Direttivo; anche per rifiutare una richiesta d'ingresso). Nella
-- Sala Direttivo resta chi l'ha deciso, non il nome di chi se n'è andato: se no la persona
-- cancellata resterebbe scritta proprio nel messaggio che ne annuncia la cancellazione.
create or replace function public.delete_member_account(p_member uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  ch uuid := (select id from channels where slug = 'direttivo');
  chi text := (select display_name from profiles where id = auth.uid());
  p profiles;
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può eliminare l''account di un membro';
  end if;
  if p_member is null or p_member = uid then
    raise exception 'Il tuo account si elimina da Impostazioni → Account';
  end if;
  select * into p from profiles where id = p_member;
  if not found then
    raise exception 'Membro non trovato';
  end if;
  perform erase_account(p_member);
  if ch is not null then
    insert into messages (channel_id, author_id, kind, body, meta)
    values (ch, uid, 'system',
            chi || case
              when p.club_role <> 'pending' then ' ha eliminato l''account di un membro.'
              when p.entry_requested_at is not null then ' ha rifiutato una richiesta d''ingresso.'
              else ' ha eliminato un''iscrizione mai completata.'
            end,
            jsonb_build_object('type', 'account_deleted'));
  end if;
  perform notify_push(jsonb_build_object('kind', 'cleanup'));
end $$;
revoke all on function public.delete_member_account(uuid) from public, anon;
grant execute on function public.delete_member_account(uuid) to authenticated;

-- ---------------------------------------------------------------- 2) pulizie di ogni notte
-- Chi scarica l'app per curiosità e si ferma a metà lasciava nome ed email per sempre, in mezzo
-- alle richieste vere. Dopo 30 giorni dall'ultimo passo l'account si cancella da solo. Mai chi
-- ha chiesto di entrare e aspetta il Direttivo, mai chi è già stato nel club.
create or replace function public.erase_unfinished_signups() returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  fermo uuid;
  n int := 0;
begin
  for fermo in
    select p.id from profiles p join auth.users u on u.id = p.id
    where p.club_role = 'pending' and p.entry_requested_at is null
      and greatest(p.created_at, p.registration_completed_at, u.last_sign_in_at)
          < app_now() - interval '30 days'
      -- Chi è già stato nel club ha accettato il regolamento, risposto o scritto qualcosa.
      and p.rules_accepted_version is null
      and not exists (select 1 from attendance a where a.player_id = p.id)
      and not exists (select 1 from messages m where m.author_id = p.id)
  loop
    perform erase_account(fermo);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.erase_unfinished_signups() from public, anon, authenticated;

-- File caricati che nessuno usa più: la foto vecchia che il telefono non è riuscito a togliere,
-- l'allegato di un messaggio mai partito, le cartelle di chi se n'è andato. Un'ora di margine per
-- quelli appena caricati, che profilo e messaggio citano solo dopo.
create or replace function public.queue_orphan_files() returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare n int;
begin
  insert into storage_cleanup (bucket, path)
  select o.bucket_id, o.name from storage.objects o
  where o.created_at < app_now() - interval '1 hour'
    -- Solo le cartelle delle persone (id/...), come le scrive l'app.
    and o.name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/'
    and case o.bucket_id
          when 'avatars' then not exists (
            select 1 from profiles p where o.name in (p.avatar_path, p.avatar_cutout_path))
          when 'chat' then not exists (select 1 from messages m where m.image_path = o.name)
            and not exists (select 1 from messages m where m.audio_path = o.name)
            and not exists (select 1 from messages m where m.replay_path = o.name)
          else false
        end
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.queue_orphan_files() from public, anon, authenticated;

do $$ begin
  -- Prima delle 3:15: a quell'ora allegati-scaduti fa togliere i file in coda.
  perform cron.schedule('pulizia-notturna', '5 3 * * *',
    'select public.erase_unfinished_signups(), public.queue_orphan_files()');
end $$;

-- ---------------------------------------------------------------- 3) i dati di chi non c'è più
-- Una volta sola: nome e cognome rimasti nei messaggi automatici, nelle note degli account
-- eliminati e nei file di chi se n'è andato prima di questa migrazione.
delete from public.messages m
where m.kind = 'system' and m.meta->>'member' is not null
  and not exists (select 1 from public.profiles p where p.id::text = m.meta->>'member');
update public.messages
set body = regexp_replace(body, '^Account di .* eliminato da (.*)\.$', '\1 ha eliminato l''account di un membro.')
where kind = 'system' and meta->>'type' = 'account_deleted' and body like 'Account di %';
do $$ begin perform public.queue_orphan_files(); end $$;

-- ---------------------------------------------------------------- 4) lo spazio del club
-- Bastava un login, anche da sospesi o con le iscrizioni chiuse, per riempire il piano gratuito
-- e fermare l'app a tutti.

-- L'indirizzo della foto di Google non si salva più: l'app non l'ha mai mostrato e poteva essere
-- lungo quanto si vuole. Un limite avrebbe fatto fallire l'accesso di chi ne ha uno lungo.
create or replace function public.profiles_no_avatar_url() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  new.avatar_url := null;
  return new;
end $$;
revoke all on function public.profiles_no_avatar_url() from public, anon, authenticated;
drop trigger if exists profiles_no_avatar_url on public.profiles;
create trigger profiles_no_avatar_url before insert or update of avatar_url on public.profiles
  for each row execute function public.profiles_no_avatar_url();
-- Aggiornando una riga il database ne ricontrolla tutti i limiti, anche quelli che la 0022 ha messo
-- solo per i dati nuovi: i testi troppo lunghi di un'iscrizione vecchia fermerebbero la migrazione,
-- quindi si accorciano nello stesso passaggio.
update public.profiles
set avatar_url = null,
    display_name = left(coalesce(nullif(btrim(display_name), ''), 'Nuovo giocatore'), 40),
    gamertag = left(gamertag, 40),
    field_position = left(field_position, 40),
    face = case when pg_column_size(face) <= 16384 then face end
where avatar_url is not null or char_length(display_name) not between 1 and 40
   or char_length(gamertag) > 40 or char_length(field_position) > 40 or pg_column_size(face) > 16384;

-- Gli altri testi che si potevano scrivere senza limite.
update public.profiles set avatar_path = null where char_length(avatar_path) > 200;
alter table public.profiles drop constraint if exists profiles_avatar_path_len;
alter table public.profiles add constraint profiles_avatar_path_len check (char_length(avatar_path) <= 200);
alter table public.shared_links drop constraint if exists shared_links_url_len;
alter table public.shared_links add constraint shared_links_url_len check (char_length(url) <= 1000) not valid;
alter table public.messages drop constraint if exists messages_meta_size;
alter table public.messages add constraint messages_meta_size check (octet_length(meta::text) <= 65536) not valid;

-- I telefoni si registrano solo con la funzione: gli ultimi 10 a persona, mai per chi è sospeso.
drop policy if exists "propri token" on public.device_tokens;
drop policy if exists "vede i propri telefoni" on public.device_tokens;
create policy "vede i propri telefoni" on public.device_tokens for select using (user_id = auth.uid());
drop policy if exists "toglie i propri telefoni" on public.device_tokens;
create policy "toglie i propri telefoni" on public.device_tokens for delete using (user_id = auth.uid());

create or replace function public.register_device_token(p_token text, p_platform text)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  if not exists (select 1 from profiles where id = uid and active) then
    raise exception 'Le notifiche sono per i membri del club';
  end if;
  -- Oggi un codice ha circa 200 caratteri; oltre 2.700 non entrerebbe nell'indice.
  if coalesce(btrim(p_token), '') = '' or char_length(p_token) > 2048 then
    raise exception 'Token non valido';
  end if;
  insert into device_tokens (token, user_id, platform, updated_at)
  values (p_token, uid, left(p_platform, 20), clock_timestamp())
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, updated_at = excluded.updated_at;
  delete from device_tokens
  where user_id = uid and token in (
    select token from device_tokens where user_id = uid order by updated_at desc, token offset 10);
end $$;
revoke all on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
-- Chi ne ha già troppi si alleggerisce subito.
delete from public.device_tokens
where token in (
  select token from (
    select token, row_number() over (partition by user_id order by updated_at desc, token) as n
    from public.device_tokens) t
  where n > 10);

-- Si può caricare una foto? Nella propria cartella, se non si è sospesi, e al massimo 6 file:
-- l'app ne tiene due (la foto e la versione senza sfondo) e toglie le vecchie. Quelli già in coda
-- per la pulizia non contano.
create or replace function public.avatar_upload_ok(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null or (storage.foldername(p_name))[1] is distinct from uid::text
     or not exists (select 1 from profiles where id = uid and active) then
    return false;
  end if;
  if (select count(*) from storage.objects o
      where o.bucket_id = 'avatars' and o.name like uid::text || '/%'
        and not exists (select 1 from storage_cleanup c
                        where c.bucket = o.bucket_id and c.path = o.name)) >= 6 then
    raise exception 'hai caricato troppe foto in poco tempo. Riprova domani';
  end if;
  return true;
end $$;
revoke all on function public.avatar_upload_ok(text) from public, anon;
grant execute on function public.avatar_upload_ok(text) to authenticated;

-- Al posto di una regola sola per tutto: leggere, caricare e togliere. Niente modifica, perché
-- l'app carica sempre un file nuovo.
drop policy if exists "avatar personale" on storage.objects;
drop policy if exists "legge le proprie foto" on storage.objects;
create policy "legge le proprie foto" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "carica le proprie foto" on storage.objects;
create policy "carica le proprie foto" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and avatar_upload_ok(name));
drop policy if exists "toglie le proprie foto" on storage.objects;
create policy "toglie le proprie foto" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
-- L'app carica foto da 720x900 (circa 200 KB). Lo stesso limite sta in PESO_MAX del ritaglio.
update storage.buckets set file_size_limit = 1024 * 1024 where id = 'avatars';

-- ---------------------------------------------------------------- 5) i messaggi delle persone
-- Quante volte una persona ha fatto una cosa da `since` in poi. Contare i messaggi non bastava:
-- chi li scrive e li elimina subito manderebbe comunque una notifica per ognuno.
create table if not exists public.action_counts (
  user_id uuid not null references public.profiles(id) on delete cascade,
  action text not null,
  since timestamptz not null,
  n int not null,
  primary key (user_id, action)
);
alter table public.action_counts enable row level security; -- nessuna policy: solo il server
revoke all on public.action_counts from anon, authenticated;
grant all on public.action_counts to service_role;

-- Conta e dice se si può ancora: al massimo p_max volte in p_window. La riga della persona fa
-- anche mettere in fila chi manda tutto nello stesso istante.
create or replace function public.within_limit(p_action text, p_max int, p_window interval) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  volte int;
begin
  insert into action_counts as a (user_id, action, since, n)
  values (auth.uid(), p_action, app_now(), 1)
  on conflict (user_id, action) do update
    set n = case when a.since > app_now() - p_window then a.n + 1 else 1 end,
        since = case when a.since > app_now() - p_window then a.since else app_now() end
  returning n into volte;
  return volte <= p_max;
end $$;
revoke all on function public.within_limit(text, int, interval) from public, anon, authenticated;

-- Con il tipo di un avviso automatico la notifica arrivava a tutti con il titolo del club e il
-- testo voluto da chi scriveva; con la data del 2099 il canale restava "da leggere" per sempre.
create or replace function public.messages_from_people() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- I messaggi automatici li scrive il server; chi non è del club lo ferma la regola del canale.
  if new.kind <> 'user' or not is_member() then return new; end if;
  new.created_at := now();
  -- Tutti i tipi che manda l'app. Un annuncio di chi non è del Direttivo lo ferma la stessa regola.
  if new.meta->>'type' not in ('poll', 'replay', 'announcement') then
    raise exception 'Questo tipo di messaggio non si può scrivere dall''app';
  end if;
  if not within_limit('message', 30, interval '1 minute') then
    raise exception 'Stai scrivendo troppo in fretta: aspetta un minuto';
  end if;
  return new;
end $$;
revoke all on function public.messages_from_people() from public, anon, authenticated;
drop trigger if exists messages_from_people on public.messages;
create trigger messages_from_people before insert on public.messages
  for each row execute function public.messages_from_people();

-- Ogni video proposto è una notifica al Direttivo.
create or replace function public.shared_links_daily_limit() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.category = 'video' and is_member() and not is_direttivo()
     and not within_limit('video', 5, interval '1 day') then
    raise exception 'Hai già proposto 5 video: per gli altri aspetta domani';
  end if;
  return new;
end $$;
revoke all on function public.shared_links_daily_limit() from public, anon, authenticated;
drop trigger if exists shared_links_daily_limit on public.shared_links;
create trigger shared_links_daily_limit before insert on public.shared_links
  for each row execute function public.shared_links_daily_limit();

-- Come nella 0023, ma chi apre, chiude e riapre la stanza dello stesso canale avvisa una volta
-- sola ogni 10 minuti.
create or replace function public.open_voice_room(p_channel uuid) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  room uuid;
  created boolean := false;
begin
  if auth.uid() is null or not can_see_channel(p_channel) then
    raise exception 'Canale non disponibile';
  end if;
  select id into room from voice_rooms where channel_id = p_channel and closed_at is null;
  if room is null then
    insert into voice_rooms (channel_id, opened_by, opened_at)
    values (p_channel, auth.uid(), app_now())
    on conflict (channel_id) where closed_at is null do nothing
    returning id into room;
    if room is null then
      select id into room from voice_rooms where channel_id = p_channel and closed_at is null;
    else
      created := true;
    end if;
  end if;
  perform join_voice_room(room, null);
  if created and not exists (select 1 from voice_rooms v
                             where v.channel_id = p_channel and v.id <> room
                               and v.opened_at > app_now() - interval '10 minutes') then
    perform notify_push(jsonb_build_object('kind', 'voice_room', 'id', room));
  end if;
  return room;
end $$;
revoke all on function public.open_voice_room(uuid) from public, anon;
grant execute on function public.open_voice_room(uuid) to authenticated;

-- ---------------------------------------------------------------- 6) password di iscrizione
-- Come nella 0037, ma i 40 errori in un'ora in tutto il club fermano solo chi ha sbagliato
-- nell'ultimo quarto d'ora. Prima fermavano tutti: un estraneo con pochi indirizzi diversi
-- teneva chiuse le iscrizioni anche a chi aveva la password giusta.
create or replace function public.signup_password_ok(p_password text) returns boolean
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  v_origin text := signup_origin();
  errori int := (select count(*) from signup_password_attempts
                 where origin = v_origin and at > now() - interval '15 minutes');
begin
  if errori >= 5
     or (errori > 0 and (select count(*) from signup_password_attempts
                         where at > now() - interval '1 hour') >= 40) then
    raise exception 'Troppi tentativi con la password del club: riprova tra 15 minuti';
  end if;
  if check_signup_password(p_password) then
    return true;
  end if;
  insert into signup_password_attempts (origin) values (v_origin);
  delete from signup_password_attempts where at < now() - interval '1 day';
  return false;
end $$;
revoke all on function public.signup_password_ok(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- 7) i trigger da ogni connessione
-- Quando si elimina un account dalla pagina Authentication di Supabase, nel percorso della
-- connessione c'è solo lo schema auth: i trigger che non dicono il loro non trovavano le funzioni
-- del club, e l'account restava (per esempio quello di chi aveva pubblicato un video).
do $$
declare f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proowner = current_user::regrole
      and exists (select 1 from pg_trigger t where t.tgfoid = p.oid)
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')
  loop
    execute format('alter function %s set search_path = public, pg_temp', f);
  end loop;
end $$;
