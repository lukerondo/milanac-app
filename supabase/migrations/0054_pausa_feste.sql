-- Le feste (dicembre 2026): niente serate il 31 dicembre, il 1° e il 6 gennaio. L'ha deciso il
-- club: senza pausa chi non risponde risulterebbe assente. È la stessa pausa che il Direttivo
-- mette dalla Sala Direttivo, quindi da lì si cambia o si toglie, e il club la legge in
-- Comunicazioni.
-- Solo i giorni non ancora passati e non già in pausa. Su un database vuoto (le prove) non
-- succede niente.
insert into public.club_breaks (starts_on, ends_on, reason)
select min(g.giorno), max(g.giorno), p.motivo
from (values (date '2026-12-31', date '2027-01-01', 'Capodanno'),
             (date '2027-01-06', date '2027-01-06', 'Epifania')) as p (dal, al, motivo)
cross join lateral (select d::date as giorno from generate_series(p.dal, p.al, interval '1 day') d) g
where g.giorno >= (public.app_now() at time zone 'Europe/Rome')::date
  and not public.club_on_break(g.giorno, array['milanac', 'futuro'])
  and exists (select 1 from public.profiles)
group by p.motivo
order by 1;

-- I due avvisi nascono nello stesso istante: in chat Capodanno viene prima dell'Epifania.
update public.messages set created_at = created_at - interval '1 millisecond'
where created_at = now() and meta->>'type' = 'club_break' and meta->>'day' < '2027-01-06';
