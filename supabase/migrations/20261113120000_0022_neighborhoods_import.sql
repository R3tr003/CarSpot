-- 0022 — Quartieri dei capoluoghi (ADR 0003): confini veri per assegnare le carte sul server.
-- Fonti a livelli, scritte in `source`: 'ufficiale' (open data del Comune), 'osm' (confini
-- disegnati in OpenStreetMap), 'ricostruito' (attorno ai punti con il nome, tagliati sul
-- comune), 'comune' (nessun dato: tutto il comune è una zona).
-- I dati grezzi arrivano in `private.neighborhood_raw` da `tools/neighborhoods` (solo service_role).

-- La tabella è vuota: si adatta senza migrare righe.
alter table public.neighborhoods
    add column city text not null,
    add column source text not null check (source in ('ufficiale', 'osm', 'ricostruito', 'comune')),
    add column source_ref text,
    alter column area type extensions.geography(MultiPolygon, 4326)
        using extensions.st_multi(area::extensions.geometry)::extensions.geography;
alter table public.neighborhoods add constraint neighborhoods_city_name_key unique (city, name);
create index neighborhoods_city_idx on public.neighborhoods(city);

create table private.neighborhood_raw (
    id       bigint generated always as identity primary key,
    city     text not null,
    kind     text not null check (kind in ('comune', 'admin9', 'admin10', 'area', 'point', 'ufficiale')),
    place    text,          -- suburb | quarter | neighbourhood (OSM), altrimenti null
    name     text,
    ref      text,          -- id OSM o identificativo della fonte
    geom     extensions.geometry(Geometry, 4326) not null
);
create index neighborhood_raw_city_idx on private.neighborhood_raw(city);

-- Import di una città: sostituisce i dati grezzi. Le aree arrivano come linee (vie dei
-- confini OSM, anche spezzate); l'area la ricostruisce `build_neighborhoods`.
create function public.import_neighborhood_raw(p_city text, p_rows jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
begin
    delete from private.neighborhood_raw where city = p_city;
    insert into private.neighborhood_raw (city, kind, place, name, ref, geom)
    select p_city, r->>'kind', r->>'place', nullif(trim(r->>'name'), ''), r->>'ref',
           extensions.st_setsrid(extensions.st_geomfromgeojson(r->'geometry'), 4326)
    from jsonb_array_elements(p_rows) r;
    return (select count(*) from private.neighborhood_raw where city = p_city);
end $$;
revoke all on function public.import_neighborhood_raw(text, jsonb) from public, anon, authenticated;
grant execute on function public.import_neighborhood_raw(text, jsonb) to service_role;

-- Costruisce i quartieri di una città dai dati grezzi e sostituisce i suoi.
-- Ordine: ufficiale > osm (gruppo di aree che copre ≥ 60% del comune e ha almeno metà dei
-- nomi noti) > ricostruito (≥ 3 nomi) > comune intero.
create function public.build_neighborhoods(p_city text) returns text
language plpgsql security definer set search_path = '' as $$
declare
    v_comune extensions.geometry;
    v_points integer;
    v_group  text;
    v_source text;
begin
    select extensions.st_multi(extensions.st_buildarea(extensions.st_collect(geom)))
      into v_comune from private.neighborhood_raw where city = p_city and kind = 'comune';
    if v_comune is null or extensions.st_isempty(v_comune) then
        raise exception 'Comune senza confine: %', p_city;
    end if;

    drop table if exists pg_temp.cand;
    create temp table cand on commit drop as
    select grp, name, ref, full_area,
           extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(
               extensions.st_intersection(full_area, v_comune)), 3)) as area
    from (select coalesce(place, kind) as grp, name, ref,
                 extensions.st_makevalid(extensions.st_buildarea(geom)) as full_area
          from private.neighborhood_raw
          where city = p_city and kind in ('ufficiale', 'admin9', 'admin10', 'area') and name is not null) s;
    -- Fuori: aree vuote e quartieri dei comuni vicini (dentro il comune per meno della metà).
    delete from pg_temp.cand where area is null or extensions.st_isempty(area)
        or extensions.st_area(area::extensions.geography) < 0.5 * extensions.st_area(full_area::extensions.geography);

    select count(distinct name) into v_points
    from private.neighborhood_raw where city = p_city and kind = 'point' and name is not null;

    if exists (select 1 from pg_temp.cand where grp = 'ufficiale') then
        v_group := 'ufficiale';
        v_source := 'ufficiale';
    else
        select grp into v_group from pg_temp.cand where grp <> 'ufficiale'
        group by grp
        having count(*) >= 5 and count(*) * 2 >= v_points
           and extensions.st_area(extensions.st_union(area)::extensions.geography)
               >= 0.6 * extensions.st_area(v_comune::extensions.geography)
        order by count(*) desc limit 1;
        v_source := case when v_group is null then null else 'osm' end;
    end if;

    delete from public.neighborhoods where city = p_city;

    if v_group is not null then
        -- Un nome ripetuto (poligoni spezzati) diventa un solo quartiere.
        insert into public.neighborhoods (name, city, source, source_ref, area)
        select name, p_city, v_source, min(ref),
               extensions.st_multi(extensions.st_collectionextract(extensions.st_union(area), 3))::extensions.geography
        from pg_temp.cand where grp = v_group group by name;
    elsif v_points >= 3 then
        -- Celle di Voronoi attorno ai punti con il nome, tagliate sul comune.
        v_source := 'ricostruito';
        insert into public.neighborhoods (name, city, source, source_ref, area)
        with pts as (
            select distinct on (name) name, ref, geom from private.neighborhood_raw
            where city = p_city and kind = 'point' and name is not null
            order by name, ref
        ), cells as (
            select (extensions.st_dump(extensions.st_voronoipolygons(
                       (select extensions.st_collect(geom) from pts), 0, v_comune))).geom as cell
        )
        select p.name, p_city, v_source, min(p.ref),
               extensions.st_multi(extensions.st_collectionextract(extensions.st_union(
                   extensions.st_intersection(c.cell, v_comune)), 3))::extensions.geography
        from pts p join cells c on extensions.st_contains(c.cell, p.geom)
        group by p.name;
    else
        v_source := 'comune';
        insert into public.neighborhoods (name, city, source, area)
        values (p_city, p_city, v_source, v_comune::extensions.geography);
    end if;
    return v_source;
end $$;
revoke all on function public.build_neighborhoods(text) from public, anon, authenticated;
grant execute on function public.build_neighborhoods(text) to service_role;
