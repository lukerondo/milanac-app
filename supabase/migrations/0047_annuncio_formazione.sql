-- Annuncio della formazione in Comunicazioni: i titolari sono quelli pubblicati, non quelli della
-- bozza (che può essere già cambiata), e chi stasera è assente non è più scritto in panchina.

-- Come nella 0036, ma da published_players e senza gli assenti.
create or replace function public.on_formation_published() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch uuid := (select id from channels where slug = 'comunicazioni');
  oggi date := (app_now() at time zone 'Europe/Rome')::date;
  -- Posto → giocatore. Un'app di prima dei titolari "congelati" non li manda: valgono i posti.
  campo jsonb := coalesce(new.published_players,
    (select jsonb_object_agg(s.slot_index, s.player_id) from formation_slots s
     where s.formation_id = new.id and s.player_id is not null), '{}');
  titolari text;
  panchina text;
begin
  if new.published_at is null or new.published_at is not distinct from old.published_at then
    return new;
  end if;
  perform notify_push(jsonb_build_object('kind', 'formation', 'id', new.id));
  if ch is null then return new; end if;
  -- Il ruolo è scritto solo nella bozza: se intanto ha cambiato modulo resta il nome.
  select string_agg(concat_ws(' ', s.label, p.display_name), ', ' order by e.key::int)
    into titolari
  from jsonb_each_text(campo) e
  join profiles p on p.id::text = e.value
  left join formation_slots s on s.formation_id = new.id and s.slot_index = e.key::int
    and new.module = coalesce(new.published_module, new.module)
  where p.active and p.club_role <> 'pending';
  select string_agg(p.display_name, ', ' order by p.display_name) into panchina
  from profiles p
  where p.active and p.club_role <> 'pending' and new.team = any(p.teams)
    and not exists (select 1 from jsonb_each_text(campo) e where e.value = p.id::text)
    and not exists (select 1 from attendance a
                    where a.player_id = p.id and a.date = oggi and a.status = 'assente');
  insert into messages (channel_id, author_id, kind, body, meta)
  values (ch, new.published_by, 'system',
          'Formazione ' || team_name(new.team) || ' (' || coalesce(new.published_module, new.module) || '): '
          || coalesce(titolari, 'da definire')
          || case when panchina is null then '' else '. Panchina: ' || panchina end
          || coalesce(E'\n' || set_pieces_line(new.published_set_pieces), ''),
          jsonb_build_object('type', 'formation', 'team', new.team, 'id', new.id));
  return new;
end $$;
revoke all on function public.on_formation_published() from public, anon, authenticated;
