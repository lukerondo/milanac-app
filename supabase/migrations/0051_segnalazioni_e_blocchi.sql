-- Segnalazioni e blocchi (dicembre 2026): si segnala un messaggio o una persona al Direttivo, si
-- nasconde chi non si vuole leggere, il Direttivo decide le parole non ammesse in chat.
--
-- Google Play e App Store lo pretendono da ogni app con una chat. Come funziona:
--  - la segnalazione conserva una copia del testo, perché chi l'ha scritto può eliminarlo
--    subito; la copia sparisce con l'account di chi l'ha scritto;
--  - al Direttivo arriva un messaggio nella sua Sala (con la notifica) che non ripete né il
--    contenuto né i nomi; si decide dall'app, Sala Direttivo → Segnalazioni;
--  - chi è segnalato non lo sa, e se è del Direttivo non vede né decide le segnalazioni su di
--    lui, finché c'è un altro membro del Direttivo;
--  - bloccare vale solo per chi blocca: niente messaggi di quella persona nella chat, nelle
--    notifiche e tra i non letti. Gli avvisi ufficiali del Direttivo restano per tutti.

-- ---------------------------------------------------------------- 1) persone bloccate
create table if not exists public.member_blocks (
  blocker_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint member_blocks_non_se_stessi check (blocker_id <> blocked_id)
);
-- Le notifiche cercano chi ha bloccato l'autore di un messaggio.
create index if not exists member_blocks_bloccato_idx on public.member_blocks (blocked_id);

alter table public.member_blocks enable row level security;
drop policy if exists "ognuno vede i propri blocchi" on public.member_blocks;
create policy "ognuno vede i propri blocchi" on public.member_blocks for select
  using (blocker_id = auth.uid());
drop policy if exists "ognuno blocca per sé" on public.member_blocks;
create policy "ognuno blocca per sé" on public.member_blocks for insert
  with check (blocker_id = auth.uid() and is_member());
drop policy if exists "ognuno toglie i propri blocchi" on public.member_blocks;
create policy "ognuno toglie i propri blocchi" on public.member_blocks for delete
  using (blocker_id = auth.uid());
grant select, insert, delete on public.member_blocks to authenticated;
grant all on public.member_blocks to service_role;

-- Come nella 0019, senza i messaggi di chi si è bloccato: né tra i non letti né come ultimo
-- messaggio del canale.
create or replace function public.chat_overview()
returns table (channel_id uuid, unread int, last_body text, last_author text, last_kind text,
               last_has_image boolean, last_has_audio boolean, last_type text, last_at timestamptz)
language sql stable set search_path = public as $$
  select c.id,
         (select count(*) from (
            select 1 from messages m
            where m.channel_id = c.id
              and m.created_at > coalesce(r.last_read_at, '-infinity'::timestamptz)
              and m.author_id is distinct from auth.uid()
              and (m.kind = 'system' or m.meta->>'type' = 'announcement'
                   or not exists (select 1 from member_blocks b
                                  where b.blocker_id = auth.uid() and b.blocked_id = m.author_id))
            limit 99) u)::int,
         lm.body, lm.author, lm.kind, lm.image_path is not null, lm.audio_path is not null,
         lm.meta->>'type', lm.created_at
  from channels c
  left join channel_reads r on r.channel_id = c.id and r.user_id = auth.uid()
  left join lateral (
    select m.body, m.kind, m.image_path, m.audio_path, m.meta, m.created_at, p.display_name as author
    from messages m left join profiles p on p.id = m.author_id
    where m.channel_id = c.id
      and (m.kind = 'system' or m.meta->>'type' = 'announcement'
           or not exists (select 1 from member_blocks b
                          where b.blocker_id = auth.uid() and b.blocked_id = m.author_id))
    order by m.created_at desc
    limit 1
  ) lm on true
  order by c.sort_order
$$;
revoke all on function public.chat_overview() from public, anon;
grant execute on function public.chat_overview() to authenticated;

-- ---------------------------------------------------------------- 2) segnalazioni
create table if not exists public.content_reports (
  id uuid primary key default gen_random_uuid(),
  -- null = chi ha segnalato non ha più l'account: la segnalazione resta.
  reporter_id uuid references public.profiles(id) on delete set null,
  -- Di chi si parla. Con il suo account spariscono la segnalazione e la copia del testo.
  member_id uuid not null references public.profiles(id) on delete cascade,
  -- Il messaggio segnalato: null se è stato eliminato, o se si è segnalata la persona.
  message_id uuid references public.messages(id) on delete set null,
  channel_id uuid references public.channels(id) on delete set null,
  -- Quando è stato scritto il messaggio: null = si è segnalata la persona.
  message_at timestamptz,
  -- La copia di quello che si leggeva ("" per una persona).
  content text not null default '',
  reason text not null check (reason in ('offese', 'molestie', 'sessuale', 'dati_privati', 'spam', 'altro')),
  note text not null default '' check (char_length(note) <= 500),
  created_at timestamptz not null default now(),
  -- Aperta finché handled_at è vuoto.
  outcome text check (outcome in ('elimina', 'sospendi', 'archivia')),
  handled_by uuid references public.profiles(id) on delete set null,
  handled_at timestamptz,
  unique (reporter_id, message_id)
);
create index if not exists content_reports_messaggio_idx on public.content_reports (message_id);
create index if not exists content_reports_membro_idx on public.content_reports (member_id);

-- Può leggere e decidere: il Direttivo, ma non chi è segnalato se c'è un altro a cui tocca.
create or replace function public.can_handle_report(p_member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select is_direttivo()
     and (p_member is distinct from auth.uid()
          or not exists (select 1 from profiles
                         where club_role = 'direttivo' and active and id <> auth.uid()))
$$;
revoke all on function public.can_handle_report(uuid) from public, anon;
grant execute on function public.can_handle_report(uuid) to authenticated;

alter table public.content_reports enable row level security;
drop policy if exists "segnalazioni al direttivo" on public.content_reports;
create policy "segnalazioni al direttivo" on public.content_reports for select
  using (can_handle_report(member_id));
-- Si scrive solo con le funzioni qui sotto.
grant select on public.content_reports to authenticated;
grant all on public.content_reports to service_role;

-- Segnala un messaggio (p_message) oppure una persona (p_member): foto, nome, motto o come si
-- comporta nella stanza vocale.
create or replace function public.report_content(
  p_reason text, p_message uuid default null, p_member uuid default null, p_note text default '')
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  m messages;
  v_member uuid := p_member;
  sala uuid := (select id from channels where slug = 'direttivo');
  prima boolean;
begin
  if not is_member() then
    raise exception 'Solo i membri del club possono segnalare';
  end if;
  if p_reason is null
     or p_reason not in ('offese', 'molestie', 'sessuale', 'dati_privati', 'spam', 'altro') then
    raise exception 'Scegli il motivo della segnalazione';
  end if;
  if p_message is not null then
    select * into m from messages where id = p_message;
    -- Lo stesso errore per un messaggio che non c'è e per uno di un canale che non si vede.
    if m.id is null or not can_see_channel(m.channel_id) then
      raise exception 'Questo messaggio non c''è più';
    end if;
    if m.kind <> 'user' or m.author_id is null then
      raise exception 'Questo messaggio non si può segnalare';
    end if;
    v_member := m.author_id;
  end if;
  if v_member is null
     or not exists (select 1 from profiles where id = v_member and club_role <> 'pending') then
    raise exception 'Membro non trovato';
  end if;
  if v_member = uid then
    raise exception 'Non puoi segnalare te stesso';
  end if;
  -- Un messaggio si segnala una volta sola, una persona una alla volta: chi ripete non riceve
  -- un errore, la segnalazione c'è già.
  if exists (select 1 from content_reports r where r.reporter_id = uid
             and (r.message_id = p_message
                  or (p_message is null and r.message_at is null and r.member_id = v_member
                      and r.handled_at is null))) then
    return;
  end if;
  if (select count(*) from content_reports
      where reporter_id = uid and created_at > app_now() - interval '1 day') >= 10 then
    raise exception 'Hai già mandato 10 segnalazioni oggi: per le altre scrivi al Direttivo';
  end if;
  -- Un avviso solo per lo stesso messaggio, anche se lo segnalano in tanti.
  prima := not exists (select 1 from content_reports r where r.handled_at is null
                       and (r.message_id = p_message
                            or (p_message is null and r.message_at is null and r.member_id = v_member)));
  insert into content_reports (reporter_id, member_id, message_id, channel_id, message_at, content,
                               reason, note, created_at)
  values (uid, v_member, m.id, m.channel_id, m.created_at,
          -- Quello che si leggeva: allegati, testo e, in un sondaggio, le risposte.
          case when m.id is null then '' else concat_ws(E'\n',
            case when m.image_path is not null then '📷 Foto' end,
            case when m.replay_path is not null then '🎬 Schema dalla lavagna' end,
            case when m.audio_path is not null then '🎤 Vocale' end,
            nullif(btrim(coalesce(m.body, '')), ''),
            case when jsonb_typeof(m.meta->'options') = 'array' then
              (select string_agg('· ' || o, E'\n' order by i)
               from jsonb_array_elements_text(m.meta->'options') with ordinality t(o, i)) end)
          end,
          p_reason, left(btrim(coalesce(p_note, '')), 500), app_now())
  on conflict (reporter_id, message_id) do nothing;
  if found and prima and sala is not null then
    insert into messages (channel_id, author_id, kind, body, meta)
    values (sala, null, 'system',
            'È arrivata una segnalazione. Si guarda da Sala Direttivo, alla voce Segnalazioni.',
            jsonb_build_object('type', 'report', 'member', v_member));
  end if;
end $$;
revoke all on function public.report_content(text, uuid, uuid, text) from public, anon;
grant execute on function public.report_content(text, uuid, uuid, text) to authenticated;

-- L'avviso lo vede chi vede la segnalazione: uno del Direttivo che è segnalato troverebbe
-- l'elenco vuoto e capirebbe che si parla di lui.
drop policy if exists "avvisi delle segnalazioni" on public.messages;
create policy "avvisi delle segnalazioni" on public.messages as restrictive for select to authenticated
  using (kind <> 'system' or meta->>'type' is distinct from 'report'
         or can_handle_report((meta->>'member')::uuid));

-- La decisione del Direttivo: "elimina" il messaggio, "sospendi" chi l'ha scritto (il messaggio
-- segnalato si elimina), "archivia" se non c'è niente da fare. Vale per tutte le segnalazioni
-- aperte sullo stesso messaggio.
create or replace function public.resolve_report(p_report uuid, p_action text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r content_reports;
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo decide sulle segnalazioni';
  end if;
  if p_action is null or p_action not in ('elimina', 'sospendi', 'archivia') then
    raise exception 'Azione non valida';
  end if;
  select * into r from content_reports where id = p_report for update;
  -- A chi è segnalato non si dice che la segnalazione esiste.
  if r.id is null or not can_handle_report(r.member_id) then
    raise exception 'Segnalazione non trovata';
  end if;
  if r.handled_at is not null then
    if r.outcome = p_action then return; end if;
    raise exception 'Su questa segnalazione ha già deciso un altro membro del Direttivo';
  end if;
  update content_reports
  set outcome = p_action, handled_by = auth.uid(), handled_at = app_now()
  where handled_at is null and (id = r.id or message_id = r.message_id);
  if p_action <> 'archivia' then
    delete from messages where id = r.message_id;
  end if;
  if p_action = 'sospendi' then
    update profiles set active = false where id = r.member_id and active;
  end if;
end $$;
revoke all on function public.resolve_report(uuid, text) from public, anon;
grant execute on function public.resolve_report(uuid, text) to authenticated;

-- Chi non vede più il canale (sospeso, tolto dal Direttivo, passato all'altra squadra) esce anche
-- dalla stanza vocale in cui si trova: al segno di vita successivo il server risponde di no e
-- l'app, anche quella vecchia, chiude la chiamata (era della 0023).
create or replace function public.voice_heartbeat(p_session uuid, p_muted boolean default false)
returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update voice_sessions s set heartbeat_at = app_now(), muted = p_muted
  where s.id = p_session and s.user_id = auth.uid() and s.left_at is null
    and exists (select 1 from voice_rooms r where r.id = s.room_id and can_see_channel(r.channel_id));
  return found;
end $$;
revoke all on function public.voice_heartbeat(uuid, boolean) from public, anon;
grant execute on function public.voice_heartbeat(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------- 3) parole non ammesse
-- L'elenco lo scrive il Direttivo (vuoto di serie) e sta in app_config, una parola per riga.
-- Il testo ridotto a parole semplici, tra spazi: minuscole, senza accenti né punteggiatura.
-- "Che SCÈMO!" diventa " che scemo ", così si confrontano parole intere.
create or replace function public.plain_words(p text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select ' ' || btrim(regexp_replace(
           translate(lower(coalesce(p, '')),
                     'àáâãäåèéêëìíîïòóôõöùúûüçñÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÇÑ',
                     'aaaaaaeeeeiiiiooooouuuucnaaaaaaeeeeiiiiooooouuuucn'),
           '[^a-z0-9]+', ' ', 'g')) || ' '
$$;
revoke all on function public.plain_words(text) from public, anon, authenticated;

create or replace function public.banned_words() returns text[]
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo vede le parole non ammesse';
  end if;
  return coalesce((select string_to_array(value, E'\n') from app_config where key = 'parole_vietate'), '{}');
end $$;
revoke all on function public.banned_words() from public, anon;
grant execute on function public.banned_words() to authenticated;

create or replace function public.set_banned_words(p_words text[]) returns text[]
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  words text[];
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo decide le parole non ammesse';
  end if;
  select coalesce(array_agg(w order by w), '{}') into words
  from (select distinct btrim(plain_words(x)) as w from unnest(coalesce(p_words, '{}')) x) t
  where w <> '';
  if cardinality(words) > 100 then
    raise exception 'Al massimo 100 parole';
  end if;
  -- Una lettera sola bloccherebbe mezza chat.
  if exists (select 1 from unnest(words) w where char_length(w) not between 2 and 40) then
    raise exception 'Ogni parola ha da 2 a 40 caratteri';
  end if;
  if cardinality(words) = 0 then
    delete from app_config where key = 'parole_vietate';
  else
    insert into app_config (key, value) values ('parole_vietate', array_to_string(words, E'\n'))
    on conflict (key) do update set value = excluded.value;
  end if;
  return words;
end $$;
revoke all on function public.set_banned_words(text[]) from public, anon;
grant execute on function public.set_banned_words(text[]) to authenticated;

-- Solo i messaggi scritti dalle persone (domanda e risposte di un sondaggio comprese).
create or replace function public.messages_banned_words() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  words text := (select value from app_config where key = 'parole_vietate');
  testo text;
begin
  if new.kind <> 'user' or words is null then return new; end if;
  testo := plain_words(concat_ws(' ', new.body, new.meta->>'options'));
  if exists (select 1 from unnest(string_to_array(words, E'\n')) w
             where position(' ' || w || ' ' in testo) > 0) then
    raise exception 'Il messaggio contiene una parola non ammessa nel club: cambiala e riprova';
  end if;
  return new;
end $$;
revoke all on function public.messages_banned_words() from public, anon, authenticated;
drop trigger if exists messages_banned_words on public.messages;
create trigger messages_banned_words before insert on public.messages
  for each row execute function public.messages_banned_words();
