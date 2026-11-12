-- CarSpot — 0017: Community (spot approssimati e quartieri).
--
-- Regola di privacy (decisione utente 2026-11-09): la coordinata esatta non lascia mai il
-- telefono. Se l'utente attiva "Mostra i miei spot nella Community", il telefono aggancia
-- lo scatto al CENTRO di una cella fissa di ~50 m (griglia deterministica, `CommunityCell`
-- in Swift) e manda solo quella. Niente invio retroattivo; spegnendo, le celle si cancellano.
-- Le carte restano leggibili solo dal proprietario: la Community passa da funzioni
-- SECURITY DEFINER che espongono solo campi pubblici (niente owner, foto, ora del giorno).
-- L'advisor 0029 (definer eseguibile da authenticated) su queste 3 funzioni è voluto.

-- 1. Cella approssimata (facoltativa: null = non condivisa).
alter table public.cards
    add column cell_lat double precision,
    add column cell_lon double precision,
    add constraint cards_cell_pair check ((cell_lat is null) = (cell_lon is null)),
    add constraint cards_cell_range check (
        cell_lat is null or (cell_lat between -90 and 90 and cell_lon between -180 and 180));
grant insert (cell_lat, cell_lon) on public.cards to authenticated;

create index cards_cell_idx on public.cards (cell_lat, cell_lon, captured_at)
    where cell_lat is not null;
create index cards_shared_area_idx on public.cards (private.norm(spotted_area), captured_at)
    where cell_lat is not null;

-- 2. Spot degli altri nel riquadro visibile (max 0,5° per lato, ultimi 60 giorni, 300 righe).
create function public.community_spots(min_lat double precision, min_lon double precision,
                                       max_lat double precision, max_lon double precision)
returns table (id uuid, cell_lat double precision, cell_lon double precision, make text,
               model text, rarity text, spotted_area text, spotted_on date)
language sql stable security definer set search_path = '' as $$
    select c.id, c.cell_lat, c.cell_lon, c.make, c.model, c.rarity, c.spotted_area,
           (c.captured_at at time zone 'UTC')::date
    from public.cards c
    where max_lat >= min_lat and max_lon >= min_lon
      and max_lat - min_lat <= 0.5 and max_lon - min_lon <= 0.5
      and c.cell_lat is not null
      and c.cell_lat between min_lat and max_lat
      and c.cell_lon between min_lon and max_lon
      and not c.is_repeat
      and c.captured_at > now() - interval '60 days'
      and c.owner_id <> (select auth.jwt() ->> 'sub')
    order by c.captured_at desc
    limit 300
$$;

-- 3. Riepilogo per quartiere (solo carte condivise, ultimi 30 giorni, max 20 quartieri).
--    Un quartiere compare solo con almeno 3 spotter diversi: non si ricostruiscono le
--    abitudini di una persona sola.
create function public.community_areas(p_areas text[])
returns table (area text, spotters integer, cars integer, rarest text, recent jsonb)
language sql stable security definer set search_path = '' as $$
    with wanted as (
        select distinct private.norm(a) as key
        from unnest(p_areas[1:20]) as a
        where private.norm(a) <> ''
    ), shared as (
        select c.owner_id, c.make, c.model, c.rarity, c.spotted_area, c.captured_at,
               w.key,
               case c.rarity when 'Leggendaria' then 3 when 'Epica' then 2
                             when 'Rara' then 1 else 0 end as rank
        from public.cards c
        join wanted w on w.key = private.norm(c.spotted_area)
        where c.cell_lat is not null
          and not c.is_repeat
          and c.captured_at > now() - interval '30 days'
    )
    select min(s.spotted_area),
           count(distinct s.owner_id)::integer,
           count(*)::integer,
           (array_agg(s.rarity order by s.rank desc, s.captured_at desc))[1],
           (select jsonb_agg(jsonb_build_object('make', r.make, 'model', r.model,
                                                'rarity', r.rarity, 'spotted_on', r.day))
            from (select s2.make, s2.model, s2.rarity,
                         (s2.captured_at at time zone 'UTC')::date as day
                  from shared s2 where s2.key = s.key
                  order by s2.captured_at desc limit 5) r)
    from shared s
    group by s.key
    having count(distinct s.owner_id) >= 3
$$;

-- 4. Spegnere la condivisione: le carte sono append-only per il client, quindi le proprie
--    celle si cancellano da qui.
create function public.community_stop_sharing() returns void
language sql volatile security definer set search_path = '' as $$
    update public.cards set cell_lat = null, cell_lon = null
    where owner_id = (select auth.jwt() ->> 'sub') and cell_lat is not null
$$;

revoke all on function public.community_spots(double precision, double precision,
    double precision, double precision) from public, anon;
revoke all on function public.community_areas(text[]) from public, anon;
revoke all on function public.community_stop_sharing() from public, anon;
grant execute on function public.community_spots(double precision, double precision,
    double precision, double precision) to authenticated;
grant execute on function public.community_areas(text[]) to authenticated;
grant execute on function public.community_stop_sharing() to authenticated;
