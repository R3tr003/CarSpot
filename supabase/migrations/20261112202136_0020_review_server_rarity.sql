-- CarSpot — 0020: rarità decisa per ogni versione del catalogo, e le verifiche (scelte a mano e
-- segnalazioni, `card_reviews`) la leggono invece di fidarsi dell'app. Più un ricontrollo della
-- "stessa auto" all'approvazione di una segnalazione.
--
-- * `car_variants.rarity`: un valore per versione (decisione utente 2026-11-12). La riempie la
--   pipeline (`tools/catalog/rarity.py`, regole di `RarityEngine` + correzioni a mano in
--   `curated/rarity_overrides.csv`); app e server la leggono, nessuno la ricalcola. Il blocco
--   `update` qui sotto equivale a `out/seed_rarity.sql` di oggi.
-- * Verifiche: serve il modello del catalogo. Marca e modello diventano quelli del catalogo (la foto
--   si verifica contro il modello che dà la rarità) e la rarità è quella della sua versione base.
--   Le carte catturate dal motore (insert diretto in `cards`) restano come prima.
-- * Stessa auto all'approvazione: se nel frattempo è arrivata una carta dello stesso modello nello
--   stesso posto (±24 ore), la segnalazione si chiude come rifiutata invece di pagare due volte.

alter table public.car_variants
    add column rarity text check (rarity in ('Comune', 'Rara', 'Epica', 'Leggendaria'));

-- Tutte le versioni vive Comuni, poi le altre per elenco.
update public.car_variants set rarity = 'Comune' where deleted_at is null;
update public.car_variants set rarity = 'Rara' where id in (
'abarth-595',
'alfa-romeo-4c',
'alfa-romeo-90',
'alfa-romeo-alfa-6',
'alfa-romeo-alfasud',
'alfa-romeo-arna',
'alfa-romeo-brera',
'alfa-romeo-giulia-1962',
'alfa-romeo-giulia-quadrifoglio',
'alfa-romeo-giulietta-1977',
'alfa-romeo-giulietta-quadrifoglio-verde',
'alfa-romeo-gt',
'alfa-romeo-gtv-and-spider',
'alfa-romeo-mito-quadrifoglio-verde',
'alfa-romeo-spider',
'alfa-romeo-stelvio-quadrifoglio',
'audi-50',
'audi-80',
'audi-a3-rs-3',
'audi-a4-rs-4',
'audi-a5-rs-5',
'audi-a6-rs-6',
'audi-a7-rs-7',
'audi-a8',
'audi-q3-rs-q3',
'audi-q8-e-tron',
'audi-q8-rs-q8',
'audi-s-and-rs-models',
'audi-tt',
'audi-tt-tt-rs',
'audi-tt-tts',
'audi-v8',
'bmw-m3',
'bmw-m6',
'bmw-serie-2-m2',
'bmw-serie-4',
'bmw-serie-4-m4',
'bmw-serie-6',
'bmw-serie-7',
'bmw-serie-8',
'bmw-x6',
'bmw-x7',
'bmw-z3',
'bmw-z4',
'cadillac-allante',
'cadillac-escalade',
'cadillac-escalade-iq',
'cadillac-xlr',
'chevrolet-bel-air',
'chevrolet-camaro',
'chevrolet-corvette',
'chevrolet-corvette-1953',
'chevrolet-corvette-c5-r',
'chevrolet-corvette-c6-zr1',
'chrysler-crossfire',
'citroen-2cv',
'citroen-ami-6',
'citroen-c-crosser',
'citroen-c6',
'citroen-cx',
'citroen-ds',
'citroen-dyane',
'citroen-gs',
'citroen-lna',
'citroen-mehari',
'citroen-visa',
'fiat-124',
'fiat-124-spider',
'fiat-125',
'fiat-126',
'fiat-127',
'fiat-128',
'fiat-128-rally',
'fiat-1300',
'fiat-132',
'fiat-500-1957',
'fiat-600-1955',
'fiat-barchetta',
'fiat-coupe',
'fiat-regata',
'fiat-ritmo',
'ford-cortina',
'ford-cougar',
'ford-escort',
'ford-focus-rs',
'ford-granada-europe',
'ford-mustang',
'ford-mustang-1964',
'ford-mustang-mach-e',
'ford-mustang-shelby-gt500',
'ford-pinto',
'ford-probe',
'ford-puma',
'ford-puma-st',
'genesis-motor-g80',
'genesis-motor-g90',
'honda-civic-type-r',
'honda-cr-z',
'honda-e',
'honda-prelude',
'honda-prelude-1978',
'honda-s2000',
'hqm-sachsenring-trabant',
'hyundai-equus',
'hyundai-pony',
'hyundai-tiburon',
'jaguar-e-pace',
'jaguar-f-pace',
'jaguar-i-pace',
'jaguar-s-type',
'jaguar-x-type',
'jaguar-xe',
'jaguar-xf-series',
'jaguar-xj-series',
'jaguar-xk',
'jeep-wagoneer',
'lada-vaz-2103',
'lancia-delta-20',
'lancia-fulvia',
'lancia-prisma',
'lancia-thesis',
'lancia-trevi',
'lancia-zeta',
'land-rover-range-rover',
'land-rover-series',
'lexus-ct',
'lexus-es',
'lexus-gs',
'lexus-gx',
'lexus-hs',
'lexus-is',
'lexus-lbx',
'lexus-lc',
'lexus-ls',
'lexus-lx',
'lexus-nx',
'lexus-rc',
'lexus-rx',
'lexus-sc',
'lexus-ux',
'lotus-2-eleven',
'lotus-eletre',
'lotus-elise',
'lotus-emira',
'lotus-esprit',
'lotus-europa-s',
'lotus-evora',
'lotus-excel',
'lotus-exige',
'maserati-3200-gt',
'maserati-coupe',
'maserati-ghibli',
'maserati-ghibli-trofeo',
'maserati-grecale',
'maserati-karif',
'maserati-levante',
'maserati-levante-trofeo',
'maserati-quattroporte',
'mazda-323',
'mazda-mx-3',
'mazda-mx-5',
'mazda-mx-6',
'mazda-rx-7',
'mazda-rx-8',
'mercedes-benz-classe-a-amg-a-35',
'mercedes-benz-classe-a-amg-a-45',
'mercedes-benz-classe-c-amg-c-63',
'mercedes-benz-classe-cl',
'mercedes-benz-classe-cla-amg-cla-45',
'mercedes-benz-classe-clk',
'mercedes-benz-classe-e-amg-e-63',
'mercedes-benz-classe-g',
'mercedes-benz-classe-gl',
'mercedes-benz-classe-s',
'mercedes-benz-classe-sl',
'mercedes-benz-classe-slk',
'mercedes-benz-eqe',
'mercedes-benz-eqs',
'mercedes-benz-eqs-suv',
'mini-hatch-cooper-s',
'mini-hatch-john-cooper-works',
'mitsubishi-eclipse',
'mitsubishi-gto',
'mitsubishi-lancer-evolution',
'nissan-300zx',
'nissan-figaro',
'nissan-z',
'nissan-z-car',
'opel-ascona',
'opel-calibra',
'opel-cascada',
'opel-commodore',
'opel-kadett',
'opel-kadett-city',
'opel-rekord',
'opel-senator',
'opel-tigra',
'peugeot-104',
'peugeot-205-gti',
'peugeot-208-gti',
'peugeot-305',
'peugeot-308-gti',
'peugeot-4007',
'peugeot-403',
'peugeot-404',
'peugeot-504',
'peugeot-604',
'peugeot-rcz',
'porsche-911',
'porsche-911-targa',
'porsche-911-turbo',
'porsche-968',
'porsche-boxster',
'porsche-cayenne',
'porsche-cayenne-turbo',
'porsche-cayman',
'porsche-cayman-cayman-gt4',
'porsche-macan',
'porsche-macan-gts',
'porsche-panamera',
'porsche-panamera-turbo',
'porsche-taycan',
'range-rover-evoque',
'range-rover-sport',
'range-rover-velar',
'renault-12',
'renault-14',
'renault-16',
'renault-18',
'renault-20',
'renault-4',
'renault-clio-iii-rs',
'renault-clio-rs',
'renault-dauphine',
'renault-megane-rs',
'renault-twingo-rs',
'renault-wind',
'rover-sd1',
'saab-90',
'skoda-120',
'skoda-fabia-rs',
'skoda-octavia-1959',
'skoda-octavia-rs',
'smart-roadster',
'subaru-360',
'subaru-alcyone-svx',
'subaru-impreza-wrx-sti',
'tesla-model',
'tesla-model-s',
'tesla-model-s-plaid',
'toyota-86',
'toyota-celica',
'toyota-celica-gt-four',
'toyota-corona',
'toyota-mr2',
'toyota-paseo',
'toyota-starlet',
'toyota-supra',
'toyota-supra-1979',
'toyota-supra-gr-supra',
'tvr-cerbera',
'tvr-griffith',
'tvr-sagaris',
'tvr-tamora',
'volkswagen-beetle',
'volkswagen-corrado',
'volkswagen-eos',
'volkswagen-golf-gti',
'volkswagen-phaeton',
'volkswagen-polo-gti',
'volkswagen-scirocco',
'volkswagen-scirocco-r',
'volkswagen-up-gti',
'volvo-200-series',
'volvo-c70');
update public.car_variants set rarity = 'Epica' where id in (
'ac-cars-cobra',
'alfa-romeo-sz',
'alpine-a110',
'aston-martin-db11',
'aston-martin-db12',
'aston-martin-db7',
'aston-martin-db9',
'aston-martin-martin-cygnet',
'aston-martin-martin-dbs',
'aston-martin-martin-dbs-superleggera',
'aston-martin-martin-dbx',
'aston-martin-martin-vantage',
'aston-martin-martin-vantage-amr',
'aston-martin-martin-virage',
'aston-martin-rapide',
'aston-martin-vanquish',
'audi-quattro',
'audi-r8',
'audi-rs-2-avant',
'bentley-arnage',
'bentley-azure',
'bentley-bentayga',
'bentley-brooklands',
'bentley-brooklands-coupe',
'bentley-continental-flying-spur',
'bentley-continental-gt',
'bentley-continental-r',
'bentley-mulsanne',
'bentley-turbo-r',
'bmw-i8',
'bmw-isetta',
'bmw-m5',
'bmw-xm',
'bmw-z1',
'bmw-z8',
'chevrolet-camaro-1966',
'citroen-sm',
'citroen-traction-avant',
'de-tomaso-guara',
'dino-246',
'dodge-viper',
'ferrari-12cilindri',
'ferrari-296',
'ferrari-296-gts',
'ferrari-328',
'ferrari-348',
'ferrari-360',
'ferrari-456',
'ferrari-458',
'ferrari-488',
'ferrari-488-pista',
'ferrari-550',
'ferrari-575m-maranello',
'ferrari-599-gtb-fiorano',
'ferrari-612-scaglietti',
'ferrari-812-superfast',
'ferrari-849-testarossa',
'ferrari-amalfi',
'ferrari-california',
'ferrari-f12-berlinetta',
'ferrari-f8',
'ferrari-f8-spider',
'ferrari-f8-tributo',
'ferrari-ff',
'ferrari-gtc4lusso',
'ferrari-luce',
'ferrari-portofino',
'ferrari-purosangue',
'ferrari-roma',
'ferrari-testarossa',
'fiat-500-topolino',
'ford-anglia',
'ford-capri',
'ford-escort-rs-turbo',
'ford-gt',
'ford-model-a',
'ford-model-t',
'ford-mustang-gt',
'ford-thunderbird',
'honda-nsx',
'honda-nsx-1990',
'jaguar-e-type',
'jaguar-xj-series-1968',
'jaguar-xjr-15',
'jaguar-xjs',
'lamborghini-aventador',
'lamborghini-aventador-svj',
'lamborghini-diablo',
'lamborghini-gallardo',
'lamborghini-gallardo-lp570-4-superleggera',
'lamborghini-huracan',
'lamborghini-huracan-performante',
'lamborghini-huracan-sto',
'lamborghini-murcielago',
'lamborghini-temerario',
'lamborghini-urus',
'lancia-delta-hf-integrale',
'lancia-gamma-1976',
'lancia-montecarlo',
'lotus-eclat',
'lotus-emeya',
'maserati-biturbo',
'maserati-granturismo',
'mclaren-570s',
'mclaren-650s',
'mclaren-720s',
'mclaren-720s-spider',
'mclaren-artura',
'mclaren-gt',
'mclaren-mp4-12c',
'mercedes-amg-gt',
'mercedes-amg-gt-4-door-coupe',
'mercedes-benz-classe-g-amg-g-63',
'mercedes-benz-slr-mclaren',
'mercedes-benz-sls-amg',
'nissan-gt-r',
'nissan-gt-r-nismo',
'nissan-silvia',
'opel-manta',
'opel-monza',
'opel-speedster',
'peugeot-203',
'polestar-1',
'pontiac-firebird',
'porsche-911-1963',
'porsche-911-gt2-rs',
'porsche-911-gt3',
'porsche-911-gt3-rs',
'porsche-912',
'porsche-914',
'porsche-924',
'porsche-928',
'porsche-944',
'porsche-taycan-turbo-s',
'renault-4cv',
'renault-fuego',
'rolls-royce-cullinan',
'rolls-royce-dawn',
'rolls-royce-ghost',
'rolls-royce-phantom',
'rolls-royce-silver-seraph',
'rolls-royce-silver-spirit',
'rolls-royce-spectre',
'ruf-automobile-ctr',
'ruf-automobile-rt-12',
'saab-92',
'saab-93',
'spyker-cars-c8',
'tesla-roadster',
'tvr-cerbera-speed-12',
'tvr-grantura',
'volkswagen-kubelwagen',
'volkswagen-scirocco-1974');
update public.car_variants set rarity = 'Leggendaria' where id in (
'alfa-romeo-33-stradale',
'alfa-romeo-8c-competizione',
'aston-martin-db5',
'aston-martin-db6',
'aston-martin-martin-db-ar1',
'aston-martin-martin-lagonda',
'aston-martin-martin-one-77',
'aston-martin-martin-valkyrie',
'aston-martin-martin-vulcan',
'aston-martin-valhalla',
'aston-martin-vantage',
'bmw-m1',
'bugatti-centodieci',
'bugatti-chiron',
'bugatti-la-voiture-noire',
'bugatti-type-101',
'bugatti-veyron',
'de-tomaso-vallelunga',
'delorean-dmc-12',
'ferrari-250',
'ferrari-250-gto',
'ferrari-288-gto',
'ferrari-308',
'ferrari-auto-avio-costruzioni-815',
'ferrari-daytona-sp3',
'ferrari-enzo',
'ferrari-f40',
'ferrari-f50',
'ferrari-fxx-k',
'ferrari-gt4-2-plus-2',
'ferrari-laferrari',
'ferrari-mondial',
'ferrari-monza-sp',
'ferrari-p4',
'ferrari-sf90-stradale',
'hennessey-performance-engineering-venom-gt',
'jaguar-xj220',
'koenigsegg-agera',
'koenigsegg-cc',
'koenigsegg-cc8s',
'koenigsegg-ccr',
'koenigsegg-ccx',
'koenigsegg-ccxr-edition',
'koenigsegg-gemera',
'koenigsegg-jesko',
'koenigsegg-one-1',
'koenigsegg-regera',
'lamborghini-350-gt',
'lamborghini-centenario',
'lamborghini-countach',
'lamborghini-countach-lpi-800-4',
'lamborghini-espada',
'lamborghini-jalpa',
'lamborghini-miura',
'lamborghini-reventon',
'lamborghini-revuelto',
'lamborghini-sesto-elemento',
'lamborghini-sian',
'lamborghini-silhouette',
'lamborghini-veneno',
'lancia-037',
'lancia-stratos',
'lexus-lfa',
'lotus-carlton',
'lotus-evija',
'maserati-kyalami',
'maserati-shamal',
'mclaren-elva',
'mclaren-f1',
'mclaren-p1',
'mclaren-senna',
'mclaren-speedtail',
'mclaren-w1',
'mercedes-amg-one',
'mercedes-benz-190-sl',
'mercedes-benz-300-sl',
'mercedes-benz-600',
'mercedes-benz-benz-patent-motorwagen',
'nio-ep9',
'nissan-skyline-gt-r',
'pagani-huayra',
'pagani-utopia',
'pagani-zonda',
'pagani-zonda-c12-s-monza',
'pagani-zonda-cinque',
'porsche-356',
'porsche-918-spyder',
'porsche-959',
'porsche-carrera-gt',
'rimac-automobili-concept-one',
'rimac-automobili-nevera',
'rolls-royce-camargue',
'rolls-royce-corniche',
'toyota-2000gt',
'volkswagen-schwimmwagen',
'w-motors-lykan-hypersport');

-- Prima di ogni nuova verifica (il nome viene prima di `card_reviews_check_correction`: i
-- controlli della 0019 vedono già marca e modello del catalogo).
create function private.assess_review() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
    v_make text;
    v_model text;
    v_rarity text;
begin
    if new.catalog_model_id is null then
        raise exception 'serve il modello del catalogo' using errcode = 'P0001';
    end if;
    select mk.name, m.name, v.rarity into v_make, v_model, v_rarity
      from public.car_models m
      join public.car_makes mk on mk.id = m.make_id
      left join public.car_variants v on v.model_id = m.id and v.is_base and v.deleted_at is null
     where m.id = new.catalog_model_id and m.deleted_at is null;
    if not found then
        raise exception 'modello non nel catalogo' using errcode = 'P0001';
    end if;
    new.make := v_make;
    new.model := v_model;
    new.rarity := coalesce(v_rarity, 'Comune');
    return new;
end $$;

create trigger card_reviews_assess before insert on public.card_reviews
    for each row execute function private.assess_review();

-- Stessa auto: stesso modello, stesso posto, ±24 ore da `p_at`, fuori dalla carta `p_card`.
create function private.same_car_exists(p_owner text, p_card uuid, p_make text, p_model text,
                                        p_area text, p_at timestamptz) returns boolean
language sql stable set search_path = '' as $$
    select private.norm(p_area) <> '' and exists (
        select 1 from public.cards c
         where c.owner_id = p_owner and c.id <> p_card
           and private.norm(c.make) = private.norm(p_make)
           and private.norm(c.model) = private.norm(p_model)
           and private.norm(c.spotted_area) = private.norm(p_area)
           and c.captured_at between p_at - interval '24 hours' and p_at + interval '24 hours')
$$;

-- Come la 0019, con il controllo "stessa auto" condiviso.
create or replace function private.check_correction() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
    v_card public.cards%rowtype;
begin
    if new.target_card_id is null then
        return new;
    end if;
    -- Due invii insieme non superano il limite.
    perform pg_advisory_xact_lock(hashtext('card_corrections:' || new.owner_id));
    select * into v_card from public.cards
     where id = new.target_card_id and owner_id = new.owner_id;
    if not found then
        raise exception 'carta non trovata' using errcode = 'P0001';
    end if;
    if v_card.is_repeat then
        raise exception 'non si corregge una ripetizione' using errcode = 'P0001';
    end if;
    if v_card.photo_path is null then
        raise exception 'la carta non ha la foto nel cloud' using errcode = 'P0001';
    end if;
    if private.norm(v_card.make) = private.norm(new.make)
       and private.norm(v_card.model) = private.norm(new.model) then
        raise exception 'stesso modello della carta' using errcode = 'P0001';
    end if;
    if private.same_car_exists(new.owner_id, v_card.id, new.make, new.model,
                               v_card.spotted_area, v_card.captured_at) then
        raise exception 'stessa auto già in collezione' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.card_reviews r
                where r.target_card_id = new.target_card_id
                  and r.status in ('pending', 'needs_review')) then
        raise exception 'segnalazione già in verifica' using errcode = 'P0001';
    end if;
    if (select count(*) from public.card_reviews r
         where r.owner_id = new.owner_id and r.target_card_id is not null
           and r.created_at > now() - interval '7 days') >= 3 then
        raise exception 'limite settimanale di segnalazioni' using errcode = 'P0001';
    end if;
    -- Dati che non decide il client: foto, posto e momento restano quelli della carta.
    new.photo_path  := v_card.photo_path;
    new.spotted_area := v_card.spotted_area;
    new.captured_at := v_card.captured_at;
    new.color_name  := v_card.color_name;
    return new;
end $$;

-- Come la 0019; in più la "stessa auto" si ricontrolla all'approvazione di una segnalazione.
create or replace function private.approve_review() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
    v_card public.cards%rowtype;
begin
    if new.status = 'approved' and old.status is distinct from 'approved' then
        if new.target_card_id is null then
            insert into public.cards (id, owner_id, make, model, year, rarity, color_name, power,
                                      agility, presence, photo_path, spotted_area, captured_at)
            values (new.id, new.owner_id, new.make, new.model, new.year, new.rarity, new.color_name,
                    new.power, new.agility, new.presence, new.photo_path, new.spotted_area,
                    new.captured_at)
            on conflict (id) do nothing;
        else
            select * into v_card from public.cards
             where id = new.target_card_id and owner_id = new.owner_id and not is_repeat
             for update;
            if found and private.same_car_exists(new.owner_id, v_card.id, new.make, new.model,
                                                 v_card.spotted_area, v_card.captured_at) then
                -- Nel frattempo è arrivata la stessa auto: niente secondo premio.
                new.status := 'rejected';
                new.ai_verdict := coalesce(new.ai_verdict, 'stessa auto già in collezione');
            elsif found then
                perform private.adjust_reward(new.owner_id,
                    private.card_xp(new.owner_id, v_card.id, new.make, new.model, new.rarity, null)
                    - private.card_xp(new.owner_id, v_card.id, v_card.make, v_card.model, v_card.rarity,
                                      v_card.captured_at));
                update public.cards
                   set make = new.make, model = new.model, year = new.year, rarity = new.rarity,
                       power = new.power, agility = new.agility, presence = new.presence
                 where id = v_card.id;
            end if;
        end if;
    end if;
    if new.status is distinct from old.status and new.status <> 'pending' then
        new.reviewed_at := coalesce(new.reviewed_at, now());
    end if;
    if new.status in ('approved', 'rejected') and old.status is distinct from new.status then
        new.resolved_by := coalesce(new.resolved_by, 'human');
    end if;
    return new;
end $$;

revoke all on all functions in schema private from public, anon, authenticated;
