-- 0027 — Quartieri: due ritocchi a `build_neighborhoods` (0026).
-- - Celle sotto 5 ettari, nate da nomi troppo vicini (Messina, Varese): unite al quartiere vicino.
-- - Città con una zona sola: prende il nome della città (a Trani era quello di una contrada).
create or replace function public.build_neighborhoods(p_city text) returns text
language plpgsql security definer set search_path = '' as $$
declare
    v_comune extensions.geometry;
    v_covered extensions.geometry;
    v_frame text;
    v_rec record;
    v_new extensions.geometry;
    v_n integer;
begin
    select extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(coalesce(
               extensions.st_buildarea(extensions.st_collect(geom)), extensions.st_buildarea(extensions.st_node(extensions.st_collectionextract(extensions.st_collect(geom), 2))))), 3))
      into v_comune from private.neighborhood_raw where city = p_city and kind = 'comune';
    if v_comune is null or extensions.st_isempty(v_comune) then
        select extensions.st_multi(extensions.st_union(geom)) into v_comune
        from private.neighborhood_raw where city = p_city and kind = 'ufficiale';
    end if;
    if v_comune is null or extensions.st_isempty(v_comune) then
        raise exception 'Comune senza confine: %', p_city;
    end if;

    drop table if exists pg_temp.cand, pg_temp.base, pg_temp.fill;
    create temp table cand on commit drop as
    select grp, name, ref, full_area,
           extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(extensions.st_intersection(full_area, v_comune)), 3)) as area
    from (select case when kind in ('ufficiale', 'admin9', 'admin10') then kind else coalesce(place, kind) end as grp,
                 name, ref,
                 extensions.st_makevalid(case when kind = 'ufficiale' then geom
                     else coalesce(extensions.st_buildarea(geom), extensions.st_buildarea(extensions.st_node(extensions.st_collectionextract(geom, 2)))) end) as full_area
          from private.neighborhood_raw
          where city = p_city and kind in ('ufficiale', 'admin9', 'admin10', 'area') and name is not null) s;
    -- Fuori: aree vuote e aree dei comuni vicini (dentro il comune per meno della metà).
    delete from pg_temp.cand where full_area is null or area is null or extensions.st_isempty(area)
        or extensions.st_area(area::extensions.geography) < 0.5 * extensions.st_area(full_area::extensions.geography);

    create temp table base (name text, source text, ref text, area extensions.geometry) on commit drop;
    create temp table fill (name text, source text, ref text, area extensions.geometry) on commit drop;

    if exists (select 1 from pg_temp.cand where grp = 'ufficiale') then
        insert into pg_temp.base select name, 'ufficiale', ref, area from pg_temp.cand where grp = 'ufficiale';
    else
        -- Cornice: circoscrizioni OSM (2–12 aree che coprono quasi tutto il comune); non sono quartieri.
        select grp into v_frame from pg_temp.cand where grp in ('admin9', 'admin10')
        group by grp
        having count(*) between 2 and 12
           and extensions.st_area(extensions.st_union(area)::extensions.geography) >= 0.9 * extensions.st_area(v_comune::extensions.geography)
        order by count(*) desc, grp limit 1;

        -- Gruppi complementari: prima i gruppi più numerosi, poi le aree più piccole.
        for v_rec in
            select c.name, c.ref, c.area from pg_temp.cand c
            join (select grp, count(*) n from pg_temp.cand group by grp) g using (grp)
            where c.grp <> 'ufficiale' and c.grp is distinct from v_frame and g.n >= 3
              and extensions.st_area(c.area::extensions.geography) >= 200000
            order by g.n desc, c.grp, extensions.st_area(c.area), c.name, c.ref
        loop
            v_new := case when v_covered is null then v_rec.area
                          else extensions.st_collectionextract(extensions.st_makevalid(extensions.st_difference(v_rec.area, v_covered)), 3) end;
            if not extensions.st_isempty(v_new)
               and extensions.st_area(v_new::extensions.geography) >= 0.8 * extensions.st_area(v_rec.area::extensions.geography) then
                insert into pg_temp.base values (v_rec.name, 'osm', v_rec.ref, v_new);
                v_covered := case when v_covered is null then v_new else extensions.st_union(v_covered, v_new) end;
            end if;
        end loop;

        -- Buchi, divisi per cornice (o il comune intero, col nome della città).
        insert into pg_temp.fill
        with gaps as (
            select coalesce(extensions.st_difference(v_comune, v_covered), v_comune) as g
        ), frames as (
            select c.name, 'osm' as source, c.ref,
                   extensions.st_collectionextract(extensions.st_makevalid(extensions.st_intersection(c.area, gaps.g)), 3) as area
            from pg_temp.cand c, gaps where c.grp = v_frame
            union all
            select p_city, 'comune', null, gaps.g from gaps where v_frame is null
        ), seeds as (
            select distinct on (r.name) r.name, r.ref, r.geom
            from private.neighborhood_raw r
            where r.city = p_city and r.kind = 'point' and r.name is not null
              and r.name not in (select b.name from pg_temp.base b)
            order by r.name, r.ref
        ), placed as (
            select s.*, f.name as frame from seeds s join frames f on extensions.st_intersects(f.area, s.geom)
        ), cells as (
            -- Un solo nome nella cornice: la cella è tutta la cornice.
            select f.name as frame, (extensions.st_dump(case when count(*) = 1 then extensions.st_expand(extensions.st_envelope(f.area), 0.01)
                       else extensions.st_voronoipolygons(extensions.st_collect(p.geom), 0, f.area) end)).geom as cell
            from frames f join placed p on p.frame = f.name group by f.name, f.area
        )
        select p.name, 'ricostruito', p.ref,
               extensions.st_collectionextract(extensions.st_makevalid(extensions.st_intersection(c.cell, f.area)), 3)
        from placed p
        join cells c on c.frame = p.frame and extensions.st_contains(c.cell, p.geom)
        join frames f on f.name = p.frame
        union all
        select f.name, f.source, f.ref, f.area from frames f
        where not exists (select 1 from placed p where p.frame = f.name);
    end if;

    -- Un nome ripetuto (poligoni spezzati, omonimi di gruppi diversi) è un solo quartiere.
    drop table if exists pg_temp.result;
    create temp table result on commit drop as
    select name,
           (array_agg(source order by array_position(array['ufficiale', 'osm', 'ricostruito', 'comune'], source)))[1] as source,
           min(ref) as ref,
           extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(extensions.st_union(area)), 3)) as area
    from (select * from pg_temp.base union all select * from pg_temp.fill) u
    where area is not null and not extensions.st_isempty(area)
    group by name;
    delete from pg_temp.result where area is null or extensions.st_isempty(area);

    -- Celle sotto 5 ettari (nomi troppo vicini): unite al quartiere confinante.
    for v_rec in
        select name, area from pg_temp.result
        where source <> 'ufficiale' and extensions.st_area(area::extensions.geography) < 50000
        order by extensions.st_area(area), name
    loop
        update pg_temp.result r
           set area = extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(extensions.st_union(r.area, v_rec.area)), 3))
         where r.name = (select name from pg_temp.result where name <> v_rec.name
                         order by extensions.st_distance(area, v_rec.area), name limit 1);
        if found then
            delete from pg_temp.result where name = v_rec.name;
        end if;
    end loop;

    -- Ritagli scoperti (confini di fonti diverse): al quartiere più vicino.
    for v_rec in
        select (extensions.st_dump(extensions.st_collectionextract(extensions.st_makevalid(extensions.st_difference(v_comune,
                    (select extensions.st_union(area) from pg_temp.result))), 3))).geom as piece
    loop
        update pg_temp.result r
           set area = extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(extensions.st_union(r.area, v_rec.piece)), 3))
         where r.name = (select name from pg_temp.result
                         order by extensions.st_distance(area, extensions.st_pointonsurface(v_rec.piece)), name limit 1);
    end loop;

    select count(*) into v_n from pg_temp.result;
    if v_n = 0 then
        raise exception 'Nessun quartiere costruito: %', p_city;
    end if;
    -- Una zona sola è il comune: nome della città, non quello dell'unico nome trovato (Trani).
    if v_n = 1 then
        update pg_temp.result set name = p_city, source = case when source = 'ufficiale' then source else 'comune' end;
    end if;

    delete from public.neighborhoods where city = p_city;
    insert into public.neighborhoods (name, city, source, source_ref, area)
    select name, p_city, source, ref, area::extensions.geography from pg_temp.result;

    return (select string_agg(source || ':' || n, ' ' order by source)
            from (select source, count(*) n from pg_temp.result group by source) s);
end $$;
revoke all on function public.build_neighborhoods(text) from public, anon, authenticated;
grant execute on function public.build_neighborhoods(text) to service_role;
