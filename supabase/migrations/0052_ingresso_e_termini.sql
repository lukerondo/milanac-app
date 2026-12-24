-- Ingresso nel club (dicembre 2026): anche chi chiede il Direttivo aspetta di essere accettato,
-- chi si iscrive accetta i Termini d'uso (almeno 14 anni) e chi aspetta riceve l'avviso.
--
--  1) Fino a qui la password del Direttivo bastava per entrarci, senza che nessuno lo
--     decidesse: chi le conosceva tutte e due leggeva i dati di tutti e poteva eliminarli.
--     Adesso aspetta come gli altri. Il primo entra ancora da solo: finché non c'è un
--     Direttivo attivo nessuno potrebbe accettarlo.
--  2) Il Direttivo può accettare come giocatore chi aveva chiesto il Direttivo.
--  3) complete_registration riceve la versione dei Termini accettata: le app di prima non la
--     mandano e si iscrivono lo stesso.
--  4) Le notifiche nel browser si accendono anche mentre si aspetta (l'avviso "Sei nel club").
--  5) L'app può sapere se un account esiste ancora: chi viene rifiutato non ce l'ha più, e
--     senza saperlo leggerebbe solo un errore.

-- ---------------------------------------------------------------- 1) chi aspetta
create or replace function public.entry_needs_approval(p_member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select signup_approval_on()
     and exists (select 1 from profiles where club_role = 'direttivo' and active and id <> p_member)
$$;
revoke all on function public.entry_needs_approval(uuid) from public, anon, authenticated;

-- Come nella 0044; chi chiede il Direttivo si riconosce già dal messaggio (e dalla notifica).
create or replace function public.post_entry_request(p_member uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch uuid := (select id from channels where slug = 'direttivo');
  p profiles;
  vero text;
  squadre text;
begin
  if ch is null then return; end if;
  select * into p from profiles where id = p_member;
  if not found then return; end if;
  select nullif(btrim(concat_ws(' ', pp.first_name, pp.last_name)), '') into vero
  from profile_private pp where pp.id = p_member;
  select string_agg(team_name(t), ' e ') into squadre from unnest(p.teams) t;
  insert into messages (channel_id, author_id, kind, body, meta)
  values (ch, null, 'system',
          left('Richiesta d''ingresso' || case when p.requested_role = 'direttivo' then ' nel DIRETTIVO' else '' end
               || ': ' || coalesce(nullif(btrim(p.display_name), ''), 'senza nome')
               || coalesce(' (' || vero || ')', '')
               || coalesce(' · ' || squadre, '')
               || coalesce(' · ' || nullif(btrim(p.field_position), ''), '')
               || '. Accettala o rifiutala da Rosa e squadre.', 2000),
          jsonb_build_object('type', 'join_request', 'member', p_member));
end $$;
revoke all on function public.post_entry_request(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2) accettato come giocatore
-- approve_member(uuid) resta com'è (la usano le app di prima): dà il ruolo chiesto. Questa fa
-- entrare come giocatore, in una squadra, anche chi aveva chiesto il Direttivo.
create or replace function public.approve_as_player(p_member uuid, p_team text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può accettare un nuovo membro';
  end if;
  if p_team is null or p_team not in ('milanac', 'futuro') then
    raise exception 'Squadra non valida';
  end if;
  -- Un altro del Direttivo ha deciso diversamente nello stesso momento: si dice, invece di
  -- far credere che sia entrato come giocatore.
  if exists (select 1 from profiles where id = p_member and club_role = 'direttivo') then
    raise exception 'È già stato accettato nel Direttivo: il ruolo si cambia da Rosa e squadre';
  end if;
  update profiles
  set requested_role = 'giocatore', direttivo_roles = '{}', teams = array[p_team]
  where id = p_member and club_role = 'pending';
  -- I controlli (richiesta fatta, account attivo) e la notifica sono gli stessi; se non
  -- passano si annulla anche la modifica qui sopra.
  perform approve_member(p_member);
end $$;
revoke all on function public.approve_as_player(uuid, text) from public, anon;
grant execute on function public.approve_as_player(uuid, text) to authenticated;

-- ---------------------------------------------------------------- 3) termini d'uso ed età
-- Quale versione dei Termini ha accettato chi si iscrive, e quando. La scrive solo
-- complete_registration; ognuno legge la propria.
create table if not exists public.terms_consents (
  user_id uuid not null references public.profiles(id) on delete cascade,
  version text not null check (char_length(version) between 1 and 20),
  accepted_at timestamptz not null default now(),
  primary key (user_id, version)
);
alter table public.terms_consents enable row level security;
drop policy if exists "il proprio consenso" on public.terms_consents;
create policy "il proprio consenso" on public.terms_consents for select using (user_id = auth.uid());
revoke all on public.terms_consents from anon, authenticated;
grant select on public.terms_consents to authenticated;
grant all on public.terms_consents to service_role;

-- Come nella 0042, con p_terms_version in fondo. Cambia anche l'età minima: 14 anni (si
-- controlla solo iscrivendosi, chi è già nel club resta com'è).
drop function if exists public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text);
create or replace function public.complete_registration(
  p_first_name text,
  p_last_name text,
  p_birth_year int,
  p_display_name text,
  p_motto text,
  p_teams text[],
  p_direttivo boolean,
  p_direttivo_password text,
  p_direttivo_roles text[],
  p_field_position text,
  p_shirt_number int,
  p_platform text,
  p_face jsonb,
  p_club_password text default null,
  p_overall int default null,
  p_play_style text default null,
  p_terms_version text default null
) returns text
language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  v_teams text[];
  v_role club_role;
  v_done timestamptz;
  v_asked timestamptz;
  v_requested club_role;
  v_mode text := signup_mode();
  v_terms text := nullif(btrim(coalesce(p_terms_version, '')), '');
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  -- Chi è già entrato nel club non ripassa di qui (squadre e ruolo li cambia il Direttivo).
  -- Il primo Direttivo, nominato dall'editor SQL prima di registrarsi, invece completa.
  select club_role, registration_completed_at, entry_requested_at, requested_role
    into v_role, v_done, v_asked, v_requested
  from profiles where id = uid;
  if v_role is null then
    raise exception 'Profilo non trovato';
  end if;
  if v_role <> 'pending' and v_done is not null then
    raise exception 'Sei già nel club: i tuoi dati si cambiano dalle Impostazioni';
  end if;
  if coalesce(btrim(p_first_name), '') = '' or char_length(btrim(p_first_name)) > 40 then
    raise exception 'Nome non valido';
  end if;
  if coalesce(btrim(p_last_name), '') = '' or char_length(btrim(p_last_name)) > 40 then
    raise exception 'Cognome non valido';
  end if;
  if p_birth_year is null
     or p_birth_year not between 1940 and extract(year from app_now() at time zone 'Europe/Rome')::int then
    raise exception 'Anno di nascita non valido';
  end if;
  if p_birth_year > extract(year from app_now() at time zone 'Europe/Rome')::int - 14 then
    raise exception 'Per iscriverti devi avere almeno 14 anni';
  end if;
  if coalesce(btrim(p_display_name), '') = '' or char_length(btrim(p_display_name)) > 14 then
    raise exception 'Nome sulla carta non valido (massimo 14 caratteri)';
  end if;
  if p_motto is not null and char_length(p_motto) > 80 then
    raise exception 'Motto troppo lungo (massimo 80 caratteri)';
  end if;
  if p_shirt_number is not null and p_shirt_number not between 1 and 99 then
    raise exception 'Numero di maglia non valido';
  end if;
  if p_field_position is not null and char_length(p_field_position) > 40 then
    raise exception 'Ruolo in campo non valido';
  end if;
  if p_face is not null and pg_column_size(p_face) > 16384 then
    raise exception 'Volto non valido';
  end if;
  -- L'overall dichiarato (quello del proprio giocatore in Pro Clubs) e lo stile di gioco:
  -- gli stessi limiti della carta.
  if p_overall is not null and p_overall not between 40 and 99 then
    raise exception 'Overall non valido (da 40 a 99)';
  end if;
  if p_play_style is not null and char_length(btrim(p_play_style)) > 24 then
    raise exception 'Stile di gioco troppo lungo (massimo 24 caratteri)';
  end if;
  if char_length(v_terms) > 20 then
    raise exception 'Versione dei Termini non valida';
  end if;
  -- Milan AC prima, senza doppioni.
  v_teams := array(select distinct t from unnest(coalesce(p_teams, '{}')) t order by t desc);
  if cardinality(v_teams) = 0 or not (v_teams <@ array['milanac', 'futuro']) then
    raise exception 'Squadra non valida';
  end if;
  if p_direttivo and (p_direttivo_roles is null or cardinality(p_direttivo_roles) = 0) then
    raise exception 'Scegli almeno un ruolo nel Direttivo';
  end if;
  if not p_direttivo and cardinality(v_teams) > 1 then
    raise exception 'Un giocatore sta in una sola squadra';
  end if;

  -- La password del club, per chi non l'ha data creando l'account. Il primo Direttivo
  -- nominato dall'editor SQL (ruolo già assegnato) non ne ha bisogno.
  if v_mode <> 'aperte' and v_role = 'pending'
     and not exists (select 1 from signup_passes where user_id = uid) then
    if v_mode = 'chiuse' then
      return 'iscrizioni_chiuse';
    end if;
    if p_club_password is null then
      raise exception 'Per registrarti serve la password del club: aggiorna l''app e riprova';
    end if;
    if not signup_password_ok(p_club_password) then
      return 'password_club_errata';
    end if;
  end if;
  -- Da qui la password del club è data (o non serviva): resta scritto, così non si richiede.
  insert into signup_passes (user_id) values (uid) on conflict do nothing;

  if p_direttivo and not direttivo_password_ok(p_direttivo_password) then
    return 'password_errata';
  end if;

  -- Vale la prima volta che si accetta quella versione.
  if v_terms is not null then
    insert into terms_consents (user_id, version) values (uid, v_terms) on conflict do nothing;
  end if;
  insert into profile_private (id, first_name, last_name, birth_year, updated_at)
  values (uid, btrim(p_first_name), btrim(p_last_name), p_birth_year, now())
  on conflict (id) do update
    set first_name = excluded.first_name, last_name = excluded.last_name,
        birth_year = excluded.birth_year, updated_at = now();
  perform set_config('milanac.registration', '1', true);
  update profiles set
    display_name = btrim(p_display_name),
    motto = nullif(btrim(coalesce(p_motto, '')), ''),
    teams = v_teams,
    requested_role = case when p_direttivo then 'direttivo' else 'giocatore' end::club_role,
    direttivo_roles = case when p_direttivo then p_direttivo_roles else '{}' end,
    field_position = p_field_position,
    shirt_number = p_shirt_number,
    platform = p_platform,
    face = p_face,
    -- Senza overall dichiarato (app di prima) resta quello che c'è, o 60.
    overall = coalesce(p_overall, overall, 60),
    play_style = coalesce(nullif(btrim(coalesce(p_play_style, '')), ''), play_style),
    registration_completed_at = now()
  where id = uid;
  -- Aspettava già e adesso chiede un altro ruolo (da giocatore al Direttivo): la richiesta
  -- letta nella Sala Direttivo non vale più, ne parte una nuova.
  if v_role = 'pending' and v_asked is not null
     and v_requested is distinct from (case when p_direttivo then 'direttivo' else 'giocatore' end)::club_role then
    perform post_entry_request(uid);
  end if;
  return 'ok';
end $$;
revoke all on function public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text, text) from public, anon;
grant execute on function public.complete_registration(text, text, int, text, text, text[], boolean, text, text[], text, int, text, jsonb, text, int, text, text) to authenticated;

-- ---------------------------------------------------------------- 4) avvisi a chi aspetta
-- Come nella 0039, ma il browser si può iscrivere anche mentre si aspetta il Direttivo: è così
-- che si scopre di essere stati accettati. Le altre notifiche scelgono da sé i membri.
create or replace function public.register_web_push(p_endpoint text, p_p256dh text, p_auth text)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  if not exists (select 1 from profiles where id = uid and active
                 and (club_role <> 'pending' or entry_requested_at is not null)) then
    raise exception 'Le notifiche sono per i membri del club';
  end if;
  insert into web_push_subscriptions (endpoint, user_id, p256dh, auth)
  values (p_endpoint, uid, p_p256dh, p_auth)
  on conflict (endpoint) do update
    set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth,
        updated_at = now();
  delete from web_push_subscriptions
  where user_id = uid and endpoint in (
    select endpoint from web_push_subscriptions
    where user_id = uid order by updated_at desc, endpoint offset 10
  );
exception when check_violation then
  raise exception 'Iscrizione alle notifiche non valida';
end $$;
revoke all on function public.register_web_push(text, text, text) from public, anon;
grant execute on function public.register_web_push(text, text, text) to authenticated;

-- ---------------------------------------------------------------- 5) l'account c'è ancora?
-- Rifiutare una richiesta elimina l'account: il telefono di chi aspettava lo chiede qui, con
-- l'id che ha tenuto, prima di dire "non è stata accettata". Anche senza accesso, perché con
-- l'account sparisce anche la sessione. Risponde solo sì o no.
create or replace function public.account_exists(p_account uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from auth.users where id = p_account)
$$;
revoke all on function public.account_exists(uuid) from public;
grant execute on function public.account_exists(uuid) to anon, authenticated;
