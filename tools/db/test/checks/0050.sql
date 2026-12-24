-- Controlli della migrazione 0050.
-- La versione minima: di serie nessuna, la legge anche chi non è ancora entrato, e dalle app
-- non si può né scrivere né usare per leggere il resto di app_config.
begin;
set local role anon;
do $$ begin
  assert app_minimum_build('android') is null and app_minimum_build('ios') is null,
    'di serie nessun minimo';
end $$;
reset role;

insert into app_config (key, value) values
  ('min_build_android', '263581412'), ('min_build_ios', 'la prossima'),
  ('segreto_di_prova', '123456789');

set local role anon;
do $$ begin
  assert app_minimum_build('android') = 263581412, 'letto prima dell''accesso';
  assert app_minimum_build('ios') is null, 'un numero scritto male non ferma nessuno';
  assert app_minimum_build('segreto_di_prova') is null and app_minimum_build('macos') is null
    and app_minimum_build(null) is null, 'solo il minimo di Android e iPhone';
end $$;
reset role;

-- Nemmeno il Direttivo la cambia dall'app: chi sbaglia numero chiude fuori tutti.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert app_minimum_build('android') = 263581412, 'e dopo l''accesso';
end $$;
select pg_temp.expect_error(
  $q$insert into app_config (key, value) values ('min_build_ios', '999999999')$q$,
  'row-level security');
update app_config set value = '999999999' where key = 'min_build_android';
delete from app_config where key = 'min_build_android';
do $$ begin
  assert app_minimum_build('android') = 263581412, 'dalle app non si cambia e non si toglie';
end $$;
reset role;
select pg_temp.as_user(null);
rollback;
