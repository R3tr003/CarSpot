-- Controllo dei quartieri, ripetibile: si lancia così com'è (MCP execute_sql o SQL editor).
-- Righe in uscita = problemi; nessuna riga = tutto a posto. Sola lettura.
-- Regole per città: geometrie valide, nomi unici, copertura del comune ≥ 95%,
-- sovrapposizioni < 1 ettaro e < 0,1% del comune, punti noti nel quartiere giusto. Dove il centro
-- del capoluogo è fra i dati grezzi (place = 'city'), non deve stare in una zona ricostruita
-- attorno a un nome lontano più di 2 km (una frazione).
with comune as (
    select city, extensions.st_multi(extensions.st_collectionextract(extensions.st_makevalid(coalesce(
               extensions.st_buildarea(extensions.st_collect(geom)),
               extensions.st_buildarea(extensions.st_node(extensions.st_collectionextract(extensions.st_collect(geom), 2))))), 3)) as g
    from private.neighborhood_raw where kind = 'comune' group by city
), cities as (
    select city from comune union select city from public.neighborhoods
), stats as (
    select c.city, count(n.id) as n, count(distinct n.name) as names,
           count(n.id) filter (where not extensions.st_isvalid(n.area::extensions.geometry)) as invalid,
           extensions.st_area(extensions.st_intersection(extensions.st_union(n.area::extensions.geometry), m.g)::extensions.geography)
               / nullif(extensions.st_area(m.g::extensions.geography), 0) as coverage,
           extensions.st_area(m.g::extensions.geography) as comune_m2
    from cities c
    left join public.neighborhoods n on n.city = c.city
    left join comune m on m.city = c.city
    group by c.city, m.g
), overlap as (
    select a.city, sum(extensions.st_area(extensions.st_intersection(a.area::extensions.geometry, b.area::extensions.geometry)::extensions.geography)) as m2
    from public.neighborhoods a
    join public.neighborhoods b on b.city = a.city and a.id < b.id and extensions.st_intersects(a.area, b.area)
    group by a.city
), points (city, label, lat, lon, expect) as (values
    ('Roma', 'Trastevere', 41.8890, 12.4690, 'Trastevere'),
    ('Roma', 'Colosseo', 41.8902, 12.4922, 'Celio|Monti'),
    ('Roma', 'Piazza Navona', 41.8992, 12.4731, 'Parione'),
    ('Roma', 'Castel Sant''Angelo', 41.9031, 12.4663, 'Borgo'),
    ('Roma', 'Mercato di Testaccio', 41.8776, 12.4757, 'Testaccio'),
    ('Milano', 'Duomo', 45.4642, 9.1900, 'Duomo'),
    ('Milano', 'Brera', 45.4719, 9.1878, 'Brera'),
    ('Milano', 'Isola', 45.4870, 9.1900, 'Isola'),
    ('Torino', 'Piazza Castello', 45.0712, 7.6856, 'Centro'),
    ('Torino', 'Via Madama Cristina', 45.0567, 7.6810, 'San Salvario'),
    ('Torino', 'Lingotto', 45.0320, 7.6660, 'Nizza'),
    ('Napoli', 'Piazza del Plebiscito', 40.8359, 14.2488, 'San Ferdinando'),
    ('Napoli', 'Piazza Vanvitelli', 40.8434, 14.2310, 'Vomero'),
    ('Napoli', 'Duomo di Napoli', 40.8524, 14.2597, 'San Lorenzo'),
    ('Bologna', 'Piazza Maggiore', 44.4938, 11.3427, 'Galvani|Malpighi|Marconi|Irnerio'),
    ('Bologna', 'Bolognina', 44.5110, 11.3480, 'Bolognina'),
    ('Bologna', 'San Luca', 44.4790, 11.2980, 'Colli|Costa Saragozza'),
    ('Firenze', 'Duomo', 43.7731, 11.2560, 'Centro|Mercato Centrale|S. Marco'),
    ('Firenze', 'Palazzo Pitti', 43.7651, 11.2500, 'Boboli|S. Spirito'),
    ('Firenze', 'Santa Croce', 43.7686, 11.2622, 'S. Croce'),
    ('Genova', 'Piazza De Ferrari', 44.4072, 8.9339, 'Portoria|Centro Storico'),
    ('Genova', 'Sampierdarena', 44.4105, 8.8940, 'Sampierdarena'),
    ('Genova', 'Nervi', 44.3820, 9.0390, 'Nervi'),
    ('Venezia', 'San Marco', 45.4341, 12.3388, 'San Marco'),
    ('Venezia', 'Rialto', 45.4380, 12.3359, 'San Polo|San Marco'),
    ('Venezia', 'Piazza Ferretto', 45.4920, 12.2430, 'Mestre'),
    ('Venezia', 'Lido', 45.4180, 12.3700, 'Lido'),
    ('Venezia', 'Burano', 45.4855, 12.4170, 'Burano'),
    ('Palermo', 'Cattedrale', 38.1145, 13.3561, 'Palazzo Reale|Monte Di Pietà|Tribunali'),
    ('Palermo', 'Politeama', 38.1250, 13.3540, 'Politeama|Libertà'),
    ('Palermo', 'Mondello', 38.2050, 13.3240, 'Mondello'),
    ('Bari', 'Basilica di San Nicola', 41.1306, 16.8701, 'San Nicola'),
    ('Verona', 'Arena', 45.4390, 10.9944, 'Città Antica'),
    ('Cesena', 'Piazza del Popolo', 44.1376, 12.2429, 'Centro')
), centre as (
    select r.city, n.name, n.source,
           (select min(extensions.st_distance(s.geom::extensions.geography, r.geom::extensions.geography))
            from private.neighborhood_raw s where s.city = r.city and s.kind = 'point' and s.ref = n.source_ref) as seed_m
    from private.neighborhood_raw r
    join public.neighborhoods n on n.city = r.city and extensions.st_intersects(n.area, r.geom::extensions.geography)
    where r.kind = 'point' and r.place = 'city'
), hits as (
    select p.*, array_agg(n.name order by n.name) filter (where n.id is not null) as found
    from points p
    left join public.neighborhoods n on n.city = p.city
        and extensions.st_intersects(n.area, extensions.st_point(p.lon, p.lat, 4326)::extensions.geography)
    group by p.city, p.label, p.lat, p.lon, p.expect
)
select city, 'vuota' as problema, null::text as dettaglio from stats where n = 0
union all select city, 'geometrie non valide', invalid::text from stats where invalid > 0
union all select city, 'nomi doppi', (n - names)::text from stats where n <> names
union all select city, 'senza confine del comune', null from stats where comune_m2 is null
union all select city, 'copertura sotto 95%', round(100 * coverage::numeric, 1)::text || '%' from stats where coverage < 0.95
union all select o.city, 'sovrapposizioni', round((o.m2 / 1e4)::numeric, 2)::text || ' ha'
    from overlap o join stats s using (city) where o.m2 >= 1e4 or o.m2 >= 0.001 * s.comune_m2
union all select city, 'punto noto: ' || label, coalesce(array_to_string(found, ' / '), 'nessun quartiere')
    from hits where coalesce(cardinality(found), 0) <> 1 or found[1] !~ expect
union all select city, 'centro in una zona lontana', name || ' (seme a ' || round((seed_m / 1000)::numeric, 1) || ' km)'
    from centre where source = 'ricostruito' and seed_m > 2000
order by 1, 2;
