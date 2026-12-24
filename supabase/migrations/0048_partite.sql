-- Partite: i gol restano di chi li ha segnati, il portiere è quello di quella sera e chi gioca
-- sa subito se una partita è spostata o annullata.
--  1) matches.scorer_ids: accanto al testo dei marcatori, il giocatore di ogni nome. Prima il nome
--     si cercava ogni volta nella rosa di oggi: chi cambiava nome sulla carta o squadra perdeva
--     tutti i gol, e alla prima correzione del risultato anche la carta blu.
--  2) Il portiere viene dalla formazione solo se è stata pubblicata il giorno della partita.
--  3) Partita spostata, annullata, con un altro avversario o di un'altra squadra: un messaggio di
--     sistema nel canale della squadra, che manda da solo la notifica.

-- ---------------------------------------------------------------- 1) marcatori
-- {"rossi": "<id>", "ospite": null}: il nome com'è scritto (minuscolo, spazi singoli) → il
-- giocatore; null = il Direttivo ha confermato che non è della rosa. Un nome che manca non è
-- stato riconosciuto. Conteggi e ordine restano nel testo.
alter table public.matches add column if not exists scorer_ids jsonb not null default '{}';

-- Le voci dell'elenco: "Rossi (2), Neri" → rossi 2, neri 1. Come `_scorerItems` nell'app.
create or replace function public.scorer_items(p_scorers text)
returns table (name text, goals int)
language sql immutable set search_path = public, pg_temp as $$
  select lower(regexp_replace(btrim(m[1]), '\s+', ' ', 'g')),
         least(coalesce(m[2], m[3], '1')::numeric, 99)::int
  from (select regexp_match(btrim(i), '^(.*?)(?:\s*[x×(]\s*(\d+)\s*\)?|\s+(\d+))?\s*$', 'i') as m
        from regexp_split_to_table(coalesce(p_scorers, ''), '[,;\n]') i) x
  where btrim(m[1]) <> ''
$$;
revoke all on function public.scorer_items(text) from public, anon, authenticated;

-- Chi è ogni nome scritto. Un nome già in p_known resta di quel giocatore; gli altri si cercano
-- nella squadra della partita: nome sulla carta, poi cognome, poi gamertag. Due giocatori allo
-- stesso livello: il nome non è di nessuno. Chi è uscito dal club vale solo se non c'è un
-- giocatore attivo con quel nome.
create or replace function public.resolve_scorers(p_scorers text, p_team text,
                                                  p_known jsonb default '{}')
returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with names as (
    select distinct name from scorer_items(p_scorers)
  ), known as (
    select name, p_known->name as id from names
    where jsonb_typeof(p_known) = 'object' and p_known ? name
      and (p_known->>name is null
           or p_known->>name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
  ), players as (
    select id, active,
           lower(regexp_replace(btrim(display_name), '\s+', ' ', 'g')) as card,
           lower(regexp_replace(btrim(display_name), '^.*\s', '')) as surname,
           lower(nullif(btrim(gamertag), '')) as tag
    from profiles
    where club_role <> 'pending' and p_team = any(teams)
  ), found as (
    select n.name, p.id,
           case when p.active then 0 else 3 end
             + case n.name when p.card then 1 when p.surname then 2 else 3 end as level
    from names n join players p on n.name in (p.card, p.surname, p.tag)
    where not exists (select 1 from known k where k.name = n.name)
  ), chosen as (
    select name, to_jsonb(min(id::text)) as id
    from found f
    where level = (select min(level) from found b where b.name = f.name)
    group by name
    having count(*) = 1
  )
  select coalesce(jsonb_object_agg(name, id), '{}')
  from (select name, id from known union all select name, id from chosen) x
$$;
revoke all on function public.resolve_scorers(text, text, jsonb) from public, anon, authenticated;

-- Gol per giocatore. Con p_ids (matches.scorer_ids) vale chi ha segnato allora, qualunque nome o
-- squadra abbia adesso; senza, i nomi si cercano nella rosa di oggi.
drop function if exists public.scorer_goals(text, text);
create or replace function public.scorer_goals(p_scorers text, p_team text, p_ids jsonb default null)
returns table (player_id uuid, goals int)
language sql stable security definer set search_path = public, pg_temp as $$
  with ids as (select coalesce(p_ids, resolve_scorers(p_scorers, p_team)) as of_name)
  select p.id, sum(i.goals)::int
  from ids cross join scorer_items(p_scorers) i
  join profiles p on p.id::text = ids.of_name->>i.name
  group by p.id
$$;
revoke all on function public.scorer_goals(text, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2) portiere
-- Il portiere della formazione pubblicata il giorno p_day (ora italiana). Prima valeva l'ultima
-- pubblicata, anche di un mese prima: ne nasceva la carta blu delle tre partite senza subire gol.
create or replace function public.match_goalkeeper(p_team text, p_day date) returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select formation_goalkeeper(p_team)
  where p_day = (select (max(published_at) at time zone 'Europe/Rome')::date
                 from formations where team = p_team)
$$;
revoke all on function public.match_goalkeeper(text, date) from public, anon, authenticated;

-- Prima di salvare una partita. Portiere: come nella 0025, ma solo dalla formazione di quel giorno.
-- Marcatori: le app vecchie mandano solo il testo, quindi i nomi nuovi li riconosce il server e
-- quelli già riconosciuti restano dei loro giocatori. Se cambia la squadra della partita i nomi si
-- cercano da capo in quella nuova.
create or replace function public.matches_before_write() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  adesso timestamp := app_now() at time zone 'Europe/Rome';
begin
  -- L'app 1.1.0 propone il giorno di oggi anche dopo mezzanotte: il risultato della partita appena
  -- finita andrebbe alle 21:30 di stasera, che deve ancora venire. È di ieri sera.
  if tg_op = 'INSERT' and new.event_id is null
     and new.goals_for is not null and new.goals_against is not null
     and adesso::time < time '06:00' and new.played_at > app_now()
     and (new.played_at at time zone 'Europe/Rome')::date = adesso::date then
    new.played_at := (new.played_at at time zone 'Europe/Rome' - interval '1 day') at time zone 'Europe/Rome';
  end if;
  if new.goalkeeper_id is null and new.goals_for is not null and new.goals_against is not null
     and (tg_op = 'INSERT' or old.goals_for is null or old.goals_against is null
          or (old.goalkeeper_id is not null
              and exists (select 1 from profiles where id = old.goalkeeper_id))) then
    new.goalkeeper_id := match_goalkeeper(new.team, (new.played_at at time zone 'Europe/Rome')::date);
  end if;
  if tg_op = 'INSERT' then
    new.scorer_ids := resolve_scorers(new.scorers, new.team, new.scorer_ids);
  elsif new.team <> old.team and new.scorer_ids is not distinct from old.scorer_ids then
    new.scorer_ids := resolve_scorers(new.scorers, new.team);
  elsif new.scorers is distinct from old.scorers
        or new.scorer_ids is distinct from old.scorer_ids then
    new.scorer_ids := resolve_scorers(new.scorers, new.team, new.scorer_ids);
  end if;
  return new;
end $$;

-- Il nome di una squadra per i confronti, come nell'app (event_results.dart): senza maiuscole,
-- accenti, spazi né punteggiatura.
create or replace function public.opponent_key(p_name text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select regexp_replace(translate(lower(p_name),
                                  'àáâãäåèéêëìíîïòóôõöùúûüçñÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÇÑ',
                                  'aaaaaaeeeeiiiiooooouuuucnaaaaaaeeeeiiiiooooouuuucn'),
                        '[^[:alnum:]]', '', 'g')
$$;
revoke all on function public.opponent_key(text) from public, anon, authenticated;

-- I risultati di questa settimana già salvati così, una volta sola: solo se la sera prima c'è
-- proprio quella partita in calendario, e la sera scritta no.
with partite as (
  select id, team, starts_at at time zone 'Europe/Rome' as quando, opponent_key(title) as titolo
  from public.events where type in ('torneo', 'amichevole')
), sbagliate as (
  select m.id, m.team, (m.played_at at time zone 'Europe/Rome')::date as giorno,
         '%vs' || opponent_key(m.opponent) as avversario
  from public.matches m
  where m.event_id is null and m.goals_for is not null and m.goals_against is not null
    and m.created_at > now() - interval '8 days' and m.played_at > m.created_at
    and (m.created_at at time zone 'Europe/Rome')::time < time '06:00'
    and (m.created_at at time zone 'Europe/Rome')::date = (m.played_at at time zone 'Europe/Rome')::date
)
update public.matches m
set played_at = (m.played_at at time zone 'Europe/Rome' - interval '1 day') at time zone 'Europe/Rome'
from sbagliate s
where m.id = s.id
  and exists (select 1 from partite p where p.quando::date = s.giorno - 1
              and p.titolo like s.avversario and (p.team is null or p.team = s.team))
  and not exists (select 1 from partite p where p.quando::date = s.giorno
                  and p.titolo like s.avversario and (p.team is null or p.team = s.team));

-- Le partite già salvate, una volta sola: solo i nomi certi. Prima di rifare match_result, così
-- non partono avvisi e le carte già date non si toccano.
update public.matches set scorer_ids = resolve_scorers(scorers, team)
where btrim(coalesce(scorers, '')) <> '' and scorer_ids = '{}';

-- Le carte blu seguono i giocatori riconosciuti, non i nomi di oggi (il resto è come nella 0025).
create or replace function public.award_blue_cards(p_match uuid, p_cascade boolean default true)
returns int
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  m matches%rowtype;
  r record;
  n int := 0;
  hat_tricks uuid[] := '{}';
  keeper_streak boolean := false;
  removed int;
  replaced int;
  nxt uuid;
begin
  select * into m from matches where id = p_match;
  if m.id is null then return 0; end if;
  if m.goals_for is not null and m.goals_against is not null then
    select coalesce(array_agg(s.player_id), '{}') into hat_tricks
    from scorer_goals(m.scorers, m.team, m.scorer_ids) s where s.goals >= 3;
    keeper_streak := m.kind = 'torneo' and m.goals_against = 0 and m.goalkeeper_id is not null
      and (select count(*) from (
             select x.goals_against, x.goalkeeper_id from matches x
             where x.team = m.team and x.kind = 'torneo' and x.id <> m.id
               and x.goals_for is not null and x.goals_against is not null
               and (x.played_at, x.created_at, x.id) < (m.played_at, m.created_at, m.id)
             order by x.played_at desc, x.created_at desc, x.id desc
             limit 2) prev
           where prev.goals_against = 0 and prev.goalkeeper_id = m.goalkeeper_id) = 2;
  end if;
  delete from special_cards
  where match_id = m.id and kind = 'blu'
    and ((reason like 'Tripletta contro %' and not (player_id = any(hat_tricks)))
      or (reason = 'Tre partite di fila senza subire gol'
          and not (keeper_streak and player_id = m.goalkeeper_id)));
  get diagnostics removed = row_count;
  -- Chi è uscito dal club tiene le sue carte, ma non ne riceve di nuove.
  for r in select p.id as player_id, p.field_position
           from profiles p where p.id = any(hat_tricks) and p.active loop
    if give_special_card(r.player_id, 'blu', coalesce(reparto_of(r.field_position), 'ATT'), 5,
                         'Tripletta contro ' || m.opponent, m.id, m.team) is not null then
      n := n + 1;
    end if;
  end loop;
  if keeper_streak then
    if give_special_card(m.goalkeeper_id, 'blu', 'POR', 5,
                         'Tre partite di fila senza subire gol', m.id, m.team) is not null then
      n := n + 1;
    end if;
  end if;
  -- La blu ha la precedenza: la nero/oro della stessa partita, se c'era, si toglie.
  delete from special_cards s
  where s.match_id = m.id and s.kind = 'nero_oro'
    and exists (select 1 from special_cards b
                where b.match_id = m.id and b.kind = 'blu' and b.player_id = s.player_id);
  get diagnostics replaced = row_count;
  -- L'annuncio in Comunicazioni, se c'è, segue le carte.
  if (removed > 0 or n > 0 or replaced > 0) and exists (
       select 1 from messages
       where kind = 'system' and meta->>'type' = 'special_cards' and meta->>'match' = m.id::text) then
    perform announce_special_cards(m.id);
  end if;
  if p_cascade and m.kind = 'torneo' then
    for nxt in select x.id from matches x
               where x.team = m.team and x.kind = 'torneo' and x.id <> m.id
                 and x.goals_for is not null and x.goals_against is not null
                 and (x.played_at, x.created_at, x.id) > (m.played_at, m.created_at, m.id)
               order by x.played_at, x.created_at, x.id
               limit 2 loop
      perform award_blue_cards(nxt, false);
    end loop;
  end if;
  return n;
end $$;
revoke all on function public.award_blue_cards(uuid, boolean) from public, anon, authenticated;

drop trigger if exists match_result on public.matches;
create trigger match_result
  after insert or update of goals_for, goals_against, scorers, scorer_ids, goalkeeper_id
  on public.matches for each row execute function public.on_match_result();

-- ---------------------------------------------------------------- 3) partita spostata o annullata
-- L'avversario di un evento, scritto dopo "vs" come lo legge l'app (matchHeadline): null se manca.
create or replace function public.event_opponent(p_title text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select btrim((regexp_match(btrim(p_title), '^(.*?)\s+vs\.?\s+(.+)$', 'i'))[2])
$$;
revoke all on function public.event_opponent(text) from public, anon, authenticated;

-- "lunedì 28 dicembre alle 21:30".
create or replace function public.italian_moment(p_at timestamptz) returns text
language sql stable set search_path = public, pg_temp as $$
  select italian_day((p_at at time zone 'Europe/Rome')::date)
      || ' alle ' || to_char(p_at at time zone 'Europe/Rome', 'HH24:MI')
$$;
revoke all on function public.italian_moment(timestamptz) from public, anon, authenticated;

-- Avvisa chi gioca quando cambia quando, contro chi o con quale squadra si gioca. Non avvisa per le
-- partite già passate né per quelle create da meno di dieci minuti (il Direttivo sta correggendo).
create or replace function public.on_match_event_changed() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  annullata boolean := tg_op = 'DELETE';
  e events;
  contro text := event_opponent(old.title);
  nuovo text;
  canale text := coalesce(old.team, 'comunicazioni');
  testo text;
begin
  if old.type not in ('torneo', 'amichevole')
     or old.created_at > app_now() - interval '10 minutes' then
    return null;
  end if;
  if not annullata then
    -- Diventata un allenamento o una riunione: la partita non c'è più.
    annullata := new.type not in ('torneo', 'amichevole');
  end if;
  if annullata then
    if old.starts_at <= app_now() then return null; end if;
    e := old;
    testo := 'Partita annullata: ' || coalesce('vs ' || contro, old.title) || ', '
             || italian_moment(old.starts_at) || '.';
  else
    e := new;
    nuovo := event_opponent(new.title);
    -- Un accento o una maiuscola corretti non sono un altro avversario; un titolo che non lo
    -- diceva (o non lo dice più) nemmeno.
    if nuovo is null or contro is null or opponent_key(nuovo) = opponent_key(contro) then
      contro := null;
    end if;
    if greatest(old.starts_at, new.starts_at) <= app_now()
       or (new.starts_at = old.starts_at and contro is null
           and new.team is not distinct from old.team) then
      return null;
    end if;
    testo := case when new.starts_at = old.starts_at then 'Partita cambiata: '
                  else 'Partita spostata: ' end
      || coalesce('vs ' || nuovo, new.title) || ', '
      || case when new.starts_at = old.starts_at then italian_moment(new.starts_at)
              when (new.starts_at at time zone 'Europe/Rome')::date
                   = (old.starts_at at time zone 'Europe/Rome')::date
              then italian_moment(new.starts_at) || ' invece che alle '
                   || to_char(old.starts_at at time zone 'Europe/Rome', 'HH24:MI')
              else 'da ' || italian_moment(old.starts_at) || ' a ' || italian_moment(new.starts_at)
         end || '.'
      || coalesce(' Prima era vs ' || contro || '.', '');
    if new.team is distinct from old.team then
      -- Lo devono sapere tutte e due le squadre: un messaggio solo, nel canale di tutti.
      canale := 'comunicazioni';
      testo := testo || case when new.team is null then ' È per tutto il club.'
                             else ' La gioca ' || team_name(new.team) || '.' end;
    end if;
  end if;
  insert into messages (channel_id, author_id, kind, body, meta)
  select c.id, auth.uid(), 'system', left(testo, 2000),
         jsonb_build_object('type', case when annullata then 'event_cancelled' else 'event_moved' end,
                            'event', e.id, 'team', e.team,
                            'day', (e.starts_at at time zone 'Europe/Rome')::date)
  from channels c where c.slug in (canale, 'comunicazioni')
  order by c.slug = canale desc limit 1;
  return null;
end $$;
revoke all on function public.on_match_event_changed() from public, anon, authenticated;
drop trigger if exists match_event_changed on public.events;
create trigger match_event_changed after update of type, title, starts_at, team or delete on public.events
  for each row execute function public.on_match_event_changed();
