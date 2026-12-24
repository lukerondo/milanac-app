-- Versione minima dell'app: il numero di build più vecchio che può ancora entrare, uno per
-- Android e uno per iPhone. Di serie non c'è, e quindi non ferma nessuno.
--
-- Sta in app_config (min_build_android, min_build_ios) e si imposta dall'editor SQL: vedi
-- docs/SETUP_SUPABASE.md. L'app lo legge all'avvio, anche prima dell'accesso, e se è più
-- vecchia mostra "Aggiorna l'app" (lib/core/app_version.dart).

-- Solo quel numero: app_config resta chiusa alle app. Ha 9 cifre, come lo scrive
-- tools/numero_build.sh; un valore scritto male vale "nessun minimo": meglio far entrare una
-- versione vecchia che chiudere fuori tutto il club.
create or replace function public.app_minimum_build(p_platform text) returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select case when value ~ '^[0-9]{9}$' then value::integer end
  from app_config
  where key = case p_platform
    when 'android' then 'min_build_android'
    when 'ios' then 'min_build_ios'
  end
$$;
revoke all on function public.app_minimum_build(text) from public;
grant execute on function public.app_minimum_build(text) to anon, authenticated;
