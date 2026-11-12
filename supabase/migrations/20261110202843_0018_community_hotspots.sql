-- CarSpot — 0018: zone calde della Community.
--
-- Dove si scatta di più e dove escono le auto più rare. Solo carte condivise (opt-in,
-- `cell_lat` non null), ultimi 30 giorni. Le celle da ~50 m si raggruppano in zone di
-- `p_zone_m` metri (il client manda la sua costante, il server la tiene fra 150 e 1000).
-- Una zona compare solo con almeno 3 spotter diversi: non si ricostruiscono le abitudini
-- di una persona sola. Centro = media dei centri cella; punteggio = auto pesate per rarità
-- (Comune 1, Rara 2, Epica 4, Leggendaria 8). L'advisor 0029 (definer eseguibile da
-- authenticated) è voluto, come per le altre funzioni Community (0017).

create function public.community_hotspots(min_lat double precision, min_lon double precision,
                                          max_lat double precision, max_lon double precision,
                                          p_zone_m integer)
returns table (center_lat double precision, center_lon double precision, cars integer,
               spotters integer, rare_cars integer, top_rarity text, score integer, area text)
language sql stable security definer set search_path = '' as $$
    with params as (
        select greatest(150, least(1000, coalesce(p_zone_m, 250)))::double precision / 111320 as step
    ), shared as (
        select c.owner_id, c.rarity, c.spotted_area, c.cell_lat, c.cell_lon,
               case c.rarity when 'Leggendaria' then 3 when 'Epica' then 2
                             when 'Rara' then 1 else 0 end as rank,
               floor(c.cell_lat / p.step) as zone_row,
               p.step
        from public.cards c, params p
        where max_lat >= min_lat and max_lon >= min_lon
          and max_lat - min_lat <= 0.5 and max_lon - min_lon <= 0.5
          and c.cell_lat is not null
          and c.cell_lat between min_lat and max_lat
          and c.cell_lon between min_lon and max_lon
          and not c.is_repeat
          and c.captured_at > now() - interval '30 days'
    ), zoned as (
        select s.*,
               floor(s.cell_lon / (s.step / greatest(cos(radians((s.zone_row + 0.5) * s.step)), 0.01))) as zone_col
        from shared s
    )
    select avg(z.cell_lat), avg(z.cell_lon),
           count(*)::integer,
           count(distinct z.owner_id)::integer,
           (count(*) filter (where z.rank >= 1))::integer,
           (array_agg(z.rarity order by z.rank desc))[1],
           sum(case z.rank when 3 then 8 when 2 then 4 when 1 then 2 else 1 end)::integer,
           mode() within group (order by z.spotted_area)
    from zoned z
    group by z.zone_row, z.zone_col
    having count(distinct z.owner_id) >= 3
    order by 7 desc
    limit 50
$$;

revoke all on function public.community_hotspots(double precision, double precision,
    double precision, double precision, integer) from public, anon;
grant execute on function public.community_hotspots(double precision, double precision,
    double precision, double precision, integer) to authenticated;
