-- CarSpot — 0015: viste di analisi su riconoscimento e verifiche (schema `analytics`).
--
-- Si leggono dal SQL editor del pannello Supabase (ruolo postgres): lo schema NON è esposto
-- da PostgREST e nessun ruolo client ha permessi. `security_invoker`: chi interroga deve già
-- poter leggere le tabelle sotto. Nessuna vista espone owner_id, zona o foto.
--
--   select * from analytics.recognition_daily;          -- precisione giorno per giorno
--   select * from analytics.recognition_by_model;       -- dove il motore è debole
--   select * from analytics.recognition_confusions;     -- coppie di errori (catalogo da pulire)
--   select * from analytics.recognition_calibration;    -- confidenza vs precisione
--   select * from analytics.review_daily;               -- verifiche: volumi, esiti, tempi Gemini
--   select * from analytics.review_agreement;           -- Gemini vs decisione finale
--   select * from analytics.review_queue;               -- coda di revisione a mano

create schema if not exists analytics;
revoke all on schema analytics from public, anon, authenticated;

-- Nome leggibile di un modello del catalogo ("Audi A5").
create or replace view analytics.model_names with (security_invoker = true) as
select m.id, mk.name || ' ' || m.name as title, m.make_id, m.popularity
from public.car_models m
join public.car_makes mk on mk.id = m.make_id;

create or replace view analytics.recognition_daily with (security_invoker = true) as
select date_trunc('day', created_at)::date                          as day,
       engine_version,
       count(*)                                                     as captures,
       round(100.0 * count(*) filter (where outcome = 'top1') / count(*), 1)            as top1_pct,
       round(100.0 * count(*) filter (where outcome in ('top1', 'top3')) / count(*), 1) as top3_pct,
       round(100.0 * count(*) filter (where outcome = 'manual') / count(*), 1)          as manual_pct,
       round(100.0 * count(*) filter (where outcome = 'none') / count(*), 1)            as none_pct,
       round(avg(top1_confidence)::numeric * 100, 1)                as avg_top1_confidence,
       round(avg(margin)::numeric * 100, 1)                         as avg_margin,
       round(avg(chosen_rank) filter (where outcome = 'manual')::numeric, 1) as avg_rank_manual
from public.recognition_feedback
group by 1, 2
order by 1 desc, 2;

-- Per modello scelto (la verità): quante volte il motore l'ha messo primo.
create or replace view analytics.recognition_by_model with (security_invoker = true) as
select f.chosen_model_id                                            as model_id,
       n.title,
       count(*)                                                     as captures,
       count(*) filter (where f.outcome = 'top1')                   as top1,
       count(*) filter (where f.outcome = 'top3')                   as top3,
       count(*) filter (where f.outcome = 'manual')                 as manual,
       round(100.0 * count(*) filter (where f.outcome = 'top1') / count(*), 1) as top1_pct,
       round(avg(f.chosen_rank)::numeric, 1)                        as avg_rank,
       count(*) filter (where f.chosen_rank is null)                as outside_top50
from public.recognition_feedback f
left join analytics.model_names n on n.id = f.chosen_model_id
where f.chosen_model_id is not null
group by 1, 2
order by captures desc, top1_pct;

-- Il motore diceva X, era Y: le coppie più frequenti sono il primo lavoro sul catalogo.
create or replace view analytics.recognition_confusions with (security_invoker = true) as
select f.candidates -> 0 ->> 'id'                                   as predicted_id,
       p.title                                                      as predicted,
       f.chosen_model_id                                            as actual_id,
       a.title                                                      as actual,
       count(*)                                                     as times,
       round(avg((f.candidates -> 0 ->> 'confidence')::numeric) * 100, 1) as avg_confidence,
       round(avg(f.chosen_rank)::numeric, 1)                        as avg_rank_of_actual
from public.recognition_feedback f
left join analytics.model_names p on p.id = f.candidates -> 0 ->> 'id'
left join analytics.model_names a on a.id = f.chosen_model_id
where f.outcome in ('top3', 'manual')
  and f.chosen_model_id is distinct from f.candidates -> 0 ->> 'id'
group by 1, 2, 3, 4
order by times desc, avg_confidence desc;

-- Per fascia di confidenza del primo: quanto spesso era giusto. Guida la soglia di preselezione (50).
create or replace view analytics.recognition_calibration with (security_invoker = true) as
select width_bucket(top1_confidence, 0, 1, 10) * 10 - 10            as confidence_from,
       width_bucket(top1_confidence, 0, 1, 10) * 10                 as confidence_to,
       count(*)                                                     as captures,
       round(100.0 * count(*) filter (where outcome = 'top1') / count(*), 1) as top1_pct,
       round(100.0 * count(*) filter (where outcome in ('top1', 'top3')) / count(*), 1) as top3_pct
from public.recognition_feedback
where outcome <> 'none'
group by 1, 2
order by 1;

create or replace view analytics.review_daily with (security_invoker = true) as
select date_trunc('day', created_at)::date                          as day,
       count(*)                                                     as submitted,
       count(*) filter (where status = 'approved')                  as approved,
       count(*) filter (where status = 'rejected')                  as rejected,
       count(*) filter (where status = 'needs_review')              as waiting_human,
       count(*) filter (where status = 'pending')                   as not_verified,
       count(*) filter (where resolved_by = 'ai')                   as decided_by_ai,
       count(*) filter (where resolved_by = 'human')                as decided_by_human,
       percentile_cont(0.5) within group (order by ai_latency_ms)   as gemini_ms_p50,
       percentile_cont(0.9) within group (order by ai_latency_ms)   as gemini_ms_p90,
       round(avg(extract(epoch from reviewed_at - created_at) / 3600)::numeric, 1) as avg_hours_to_decision
from public.card_reviews
group by 1
order by 1 desc;

-- Casi passati da una persona: Gemini era d'accordo con la decisione finale?
create or replace view analytics.review_agreement with (security_invoker = true) as
select ai_verdict,
       status                                                       as final_status,
       count(*)                                                     as reviews,
       round(avg(ai_confidence)::numeric * 100, 1)                  as avg_ai_confidence
from public.card_reviews
where resolved_by = 'human'
group by 1, 2
order by reviews desc;

-- Coda per la revisione a mano, dalla più vecchia. La foto: bucket `spots`, `photo_path`.
-- Si approva/rifiuta con: update public.card_reviews set status = 'approved' where id = '…';
create or replace view analytics.review_queue with (security_invoker = true) as
select id, created_at, make, model, year, ai_verdict, ai_confidence, ai_detected, photo_path
from public.card_reviews
where status = 'needs_review'
order by created_at;

revoke all on all tables in schema analytics from public, anon, authenticated;
