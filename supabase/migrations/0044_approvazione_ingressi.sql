-- Ingresso approvato dal Direttivo (dicembre 2026). Con l'app sugli store chiunque può
-- scaricarla: la password di iscrizione resta il primo filtro, ma se gira fuori dal club
-- basta conoscerla per entrare. Da adesso un giocatore che accetta il regolamento chiede
-- di entrare e resta in attesa finché un membro del Direttivo non lo accetta (Sala
-- Direttivo → Rosa e squadre). Rifiutare = eliminare l'account (delete_member_account).
--
-- - Vale per chi chiede di entrare come giocatore. Chi chiede il Direttivo ha già dato la
--   password del Direttivo, che conosce solo il Direttivo, ed entra come prima.
-- - Se nel club non c'è nessun Direttivo attivo si entra come prima (nessuno potrebbe
--   accettare).
-- - Il Direttivo la spegne e la riaccende dalle Impostazioni (set_signup_approval);
--   senza la riga in app_config è accesa.

-- ---------------------------------------------------------------- 1) richiesta d'ingresso
alter table public.profiles add column if not exists entry_requested_at timestamptz;

-- La richiesta la scrive solo il server (regolamento accettato): come ruolo e squadre, il
-- membro non se la cambia da solo.
create or replace function public.prevent_self_role_change() returns trigger
language plpgsql as $$
begin
  if current_setting('milanac.registration', true) = '1' then
    perform set_config('milanac.registration', '', true);
    return new;
  end if;
  -- auth.uid() è null dall'editor SQL / service role.
  if auth.uid() is not null and not is_direttivo() and (
       new.club_role is distinct from old.club_role
    or new.requested_role is distinct from old.requested_role
    or new.teams is distinct from old.teams
    or new.active is distinct from old.active
    or new.joined_at is distinct from old.joined_at
    or new.overall is distinct from old.overall
    or new.direttivo_roles is distinct from old.direttivo_roles
    or new.registration_completed_at is distinct from old.registration_completed_at
    or new.rules_accepted_version is distinct from old.rules_accepted_version
    or new.rules_accepted_at is distinct from old.rules_accepted_at
    or new.entry_requested_at is distinct from old.entry_requested_at) then
    raise exception 'Solo il Direttivo può cambiare ruolo, squadra, stato, overall o data d''ingresso';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 2) accesa o spenta
create or replace function public.signup_approval_on() returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from app_config where key = 'signup_approval' and value = 'off')
$$;
revoke all on function public.signup_approval_on() from public, anon, authenticated;

-- Per le Impostazioni del Direttivo.
create or replace function public.signup_approval_status() returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo vede questa impostazione';
  end if;
  return signup_approval_on();
end $$;
revoke all on function public.signup_approval_status() from public, anon;
grant execute on function public.signup_approval_status() to authenticated;

create or replace function public.set_signup_approval(p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può cambiare l''approvazione dei nuovi iscritti';
  end if;
  if coalesce(p_on, true) then
    delete from app_config where key = 'signup_approval';
  else
    insert into app_config (key, value) values ('signup_approval', 'off')
    on conflict (key) do update set value = excluded.value;
  end if;
end $$;
revoke all on function public.set_signup_approval(boolean) from public, anon;
grant execute on function public.set_signup_approval(boolean) to authenticated;

-- Chi deve aspettare il Direttivo per entrare.
create or replace function public.entry_needs_approval(p_member uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select signup_approval_on()
     and coalesce((select requested_role from profiles where id = p_member) <> 'direttivo', true)
     and exists (select 1 from profiles where club_role = 'direttivo' and active and id <> p_member)
$$;
revoke all on function public.entry_needs_approval(uuid) from public, anon, authenticated;

-- Il messaggio nella Sala Direttivo (che manda anche la notifica al Direttivo).
create or replace function public.post_entry_request(p_member uuid) returns void
language plpgsql security definer set search_path = public as $$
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
          left('Richiesta d''ingresso: ' || coalesce(nullif(btrim(p.display_name), ''), 'senza nome')
               || coalesce(' (' || vero || ')', '')
               || coalesce(' · ' || squadre, '')
               || coalesce(' · ' || nullif(btrim(p.field_position), ''), '')
               || '. Accettala o rifiutala da Rosa e squadre.', 2000),
          jsonb_build_object('type', 'join_request', 'member', p_member));
end $$;
revoke all on function public.post_entry_request(uuid) from public, anon, authenticated;

-- Chi esce dall'attesa da solo deve aver dato la password del club (come signup_gate_enter):
-- con l'approvazione serve anche per chiedere di entrare.
create or replace function public.require_signup_pass(p_member uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if signup_mode() <> 'aperte'
     and not exists (select 1 from signup_passes where user_id = p_member) then
    raise exception 'Per entrare nel club serve la password di iscrizione: chiedila al Direttivo';
  end if;
end $$;
revoke all on function public.require_signup_pass(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3) regolamento accettato
-- Come prima, ma un giocatore che deve aspettare il Direttivo resta "in attesa" con la
-- richiesta scritta (una volta sola: riaccettare una versione nuova non la ripete).
create or replace function public.accept_rules(p_version int) returns void
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  latest int := (select max(number) from rules_versions);
  done timestamptz;
  v_role club_role;
  asked timestamptz;
  waits boolean;
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  if latest is null or p_version is distinct from latest then
    raise exception 'Versione del regolamento non aggiornata';
  end if;
  select registration_completed_at, club_role, entry_requested_at into done, v_role, asked
  from profiles where id = uid;
  if done is null then
    raise exception 'Completa prima la registrazione';
  end if;
  waits := v_role = 'pending' and entry_needs_approval(uid);
  if waits then
    perform require_signup_pass(uid);
  end if;
  perform set_config('milanac.registration', '1', true);
  update profiles set
    rules_accepted_version = p_version,
    rules_accepted_at = now(),
    entry_requested_at = case when waits then coalesce(entry_requested_at, now()) else entry_requested_at end,
    club_role = case when club_role = 'pending' and not waits then requested_role else club_role end
  where id = uid;
  if waits and asked is null then
    perform post_entry_request(uid);
  end if;
end $$;
revoke all on function public.accept_rules(int) from public, anon;
grant execute on function public.accept_rules(int) to authenticated;

-- Ingresso senza regolamento pubblicato: stessa regola.
create or replace function public.enter_club() returns void
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  done timestamptz;
  v_role club_role;
  asked timestamptz;
begin
  if uid is null then
    raise exception 'Non autenticato';
  end if;
  if exists (select 1 from rules_versions) then
    raise exception 'C''è un regolamento da accettare';
  end if;
  select registration_completed_at, club_role, entry_requested_at into done, v_role, asked
  from profiles where id = uid;
  if done is null then
    raise exception 'Completa prima la registrazione';
  end if;
  if v_role = 'pending' and entry_needs_approval(uid) then
    perform require_signup_pass(uid);
    if asked is null then
      perform set_config('milanac.registration', '1', true);
      update profiles set entry_requested_at = now() where id = uid;
      perform post_entry_request(uid);
    end if;
    return;
  end if;
  perform set_config('milanac.registration', '1', true);
  update profiles set
    club_role = case when club_role = 'pending' then requested_role else club_role end
  where id = uid;
end $$;
revoke all on function public.enter_club() from public, anon;
grant execute on function public.enter_club() to authenticated;

-- ---------------------------------------------------------------- 4) il Direttivo accetta
create or replace function public.approve_member(p_member uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p profiles;
begin
  if not is_direttivo() then
    raise exception 'Solo il Direttivo può accettare un nuovo membro';
  end if;
  select * into p from profiles where id = p_member for update;
  if not found then
    raise exception 'Membro non trovato';
  end if;
  -- Già accettato (due del Direttivo nello stesso momento): niente da fare.
  if p.club_role <> 'pending' then
    return;
  end if;
  if not p.active then
    raise exception 'Account sospeso: riattivalo prima di accettarlo';
  end if;
  if p.entry_requested_at is null then
    raise exception 'Non ha ancora chiesto di entrare: deve finire la registrazione e accettare il regolamento';
  end if;
  update profiles set club_role = requested_role where id = p_member;
  perform notify_push(jsonb_build_object('kind', 'member_approved', 'users', jsonb_build_array(p_member)));
end $$;
revoke all on function public.approve_member(uuid) from public, anon;
grant execute on function public.approve_member(uuid) to authenticated;

-- L'avviso del nuovo ingresso dice chi l'ha accettato (senza approvazione, come prima).
create or replace function public.on_member_joined() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ch uuid := (select id from channels where slug = 'direttivo');
  vero text;
  squadre text;
  chi text;
begin
  if ch is null then return new; end if;
  select nullif(btrim(concat_ws(' ', pp.first_name, pp.last_name)), '') into vero
  from profile_private pp where pp.id = new.id;
  select string_agg(team_name(t), ' e ') into squadre from unnest(new.teams) t;
  if new.entry_requested_at is not null and auth.uid() is not null and auth.uid() <> new.id then
    select nullif(btrim(display_name), '') into chi from profiles where id = auth.uid();
  end if;
  insert into messages (channel_id, author_id, kind, body, meta)
  values (ch, new.id, 'system',
          left('Nuovo ingresso: ' || coalesce(nullif(btrim(new.display_name), ''), 'senza nome')
               || coalesce(' (' || vero || ')', '')
               || ' · ' || case when new.club_role = 'direttivo' then 'Direttivo' else 'Giocatore' end
               || coalesce(' · ' || squadre, '')
               || coalesce(' · ' || nullif(btrim(new.field_position), ''), '')
               || coalesce(' · overall ' || new.overall, '')
               || case
                    when chi is not null then
                      '. Accettato da ' || chi || '. Controllate l''overall (si corregge dalla sua carta).'
                    else
                      '. Controllate l''overall (si corregge dalla sua carta) e, se non lo conoscete, '
                      || 'toglietelo dalla Rosa.'
                  end, 2000),
          jsonb_build_object('type', 'new_member', 'member', new.id));
  return new;
end $$;
