-- CarSpot — 0016: schede dei modelli del catalogo (dati tecnici, storia, testi, indizi visivi).
--
-- Una riga per modello di `car_models` (facoltativa: si riempie a ondate, dai più popolari).
-- Serve a due cose:
--   * la scheda dell'auto nell'app (dati, generazioni, descrizione, curiosità);
--   * il riconoscimento: `visual_cues_en` arricchisce le frasi di SigLIP2 ("smart #1" da solo
--     non dice niente al modello; "compact electric SUV with frameless doors" sì).
-- Fonti: Wikidata (CC0) per i numeri; i testi li scriviamo noi (mai copiati da Wikipedia).
-- `data_quality`: 'verified' = numeri da una fonte in `sources`; 'estimated' = stima da ricontrollare.
-- Lettura come il resto del catalogo (utenti loggati); scrive solo il service role.

create table public.car_model_details (
    model_id        text primary key references public.car_models (id) on update cascade on delete cascade,
    -- Segmento europeo: A citycar … F lusso, J SUV, M monovolume, S sportiva.
    segment         text check (segment in ('A', 'B', 'C', 'D', 'E', 'F', 'J', 'M', 'S')),
    powertrains     text[] not null default '{}'
                    check (powertrains <@ array['petrol', 'diesel', 'hybrid', 'plug_in_hybrid', 'electric',
                                                'hydrogen', 'lpg', 'cng']::text[]),
    power_kw_min    smallint check (power_kw_min > 0),
    power_kw_max    smallint check (power_kw_max >= power_kw_min),
    top_speed_kmh   smallint check (top_speed_kmh between 50 and 500),
    acceleration_s  numeric(4, 1) check (acceleration_s between 1 and 60),   -- 0-100 km/h, versione più veloce
    length_mm       smallint check (length_mm between 2000 and 7000),
    weight_kg       smallint check (weight_kg between 400 and 4000),
    seats           smallint check (seats between 1 and 9),
    price_eur_from  integer check (price_eur_from > 0),                      -- listino nuovo indicativo
    units_built     integer check (units_built > 0),
    designer        text check (char_length(designer) <= 120),
    built_in        text[] not null default '{}',                            -- paesi ISO 3166-1 alpha-2
    -- [{"name": "Mk8", "code": "CD1", "yearStart": 2019, "yearEnd": null}] in ordine cronologico.
    generations     jsonb not null default '[]' check (jsonb_typeof(generations) = 'array'),
    description_it  text check (char_length(description_it) <= 600),
    description_en  text check (char_length(description_en) <= 600),
    fun_fact_it     text check (char_length(fun_fact_it) <= 300),
    fun_fact_en     text check (char_length(fun_fact_en) <= 300),
    -- Solo per il riconoscimento (non va nell'app): aspetto, carrozzeria, dettagli distintivi.
    visual_cues_en  text check (char_length(visual_cues_en) <= 300),
    -- [{"kind": "wikidata", "id": "Q…"}, {"kind": "url", "url": "…"}]
    sources         jsonb not null default '[]' check (jsonb_typeof(sources) = 'array'),
    data_quality    text not null default 'estimated' check (data_quality in ('verified', 'estimated')),
    updated_at      timestamptz not null default now()
);

create index car_model_details_updated_idx on public.car_model_details (updated_at);

alter table public.car_model_details enable row level security;
revoke all on public.car_model_details from public, anon, authenticated;
grant select on public.car_model_details to authenticated;

create policy "car_model_details: lettura" on public.car_model_details
    for select to authenticated using (true);
