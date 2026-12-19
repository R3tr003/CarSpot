-- CarSpot — 0025: quartieri nel riquadro della mappa (confini pubblici, nessun dato degli utenti).
-- Riquadro max 0,5° per lato (come la Community), al massimo 400 righe. I confini si semplificano
-- in proporzione al riquadro (1/2000: meno di un pixel) e tornano come coordinate GeoJSON di un
-- MultiPolygon ([lon, lat]), più un punto interno per il nome. SECURITY INVOKER: vale la policy
-- di lettura di `neighborhoods`.
create function public.neighborhoods_in_view(min_lat double precision, min_lon double precision,
                                             max_lat double precision, max_lon double precision)
returns table (id uuid, name text, city text, label_lat double precision,
               label_lon double precision, polygons jsonb)
language sql stable security invoker set search_path = '' as $$
    select n.id, n.name, n.city,
           extensions.st_y(extensions.st_pointonsurface(n.area::extensions.geometry)),
           extensions.st_x(extensions.st_pointonsurface(n.area::extensions.geometry)),
           extensions.st_asgeojson(extensions.st_multi(extensions.st_simplifypreservetopology(
               n.area::extensions.geometry,
               greatest(max_lat - min_lat, max_lon - min_lon) / 2000)), 5)::jsonb -> 'coordinates'
    from public.neighborhoods n
    where max_lat > min_lat and max_lon > min_lon
      and max_lat - min_lat <= 0.5 and max_lon - min_lon <= 0.5
      and n.area operator(extensions.&&)
          extensions.st_makeenvelope(min_lon, min_lat, max_lon, max_lat, 4326)::extensions.geography
    order by n.id
    limit 400
$$;

revoke all on function public.neighborhoods_in_view(double precision, double precision,
    double precision, double precision) from public, anon;
grant execute on function public.neighborhoods_in_view(double precision, double precision,
    double precision, double precision) to authenticated;
