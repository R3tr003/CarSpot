-- CarSpot — 0014: dati per misurare e migliorare il riconoscimento.
--
-- * public.recognition_feedback: una riga per cattura con i suggerimenti del motore on-device e
--   la scelta dell'utente (la "verità" gratis: quale auto era davvero). Serve a misurare la
--   precisione reale, trovare gli errori del catalogo e, col vettore della foto (768 numeri
--   ricavati dalla foto GIÀ anonimizzata, mai la foto), costruire prototipi per modello.
--   Niente zona, niente coordinate, niente foto. L'app la scrive solo col consenso statistiche.
--   Il client può solo inserire le proprie righe (nessuna lettura, nessuna modifica).
-- * public.card_reviews: chi ha deciso la verifica (`resolved_by`), con che modello e in quanto
--   tempo ha risposto Gemini. `reviewed_at` (0013) resta l'ora della decisione.

create extension if not exists vector with schema extensions;

create table public.recognition_feedback (
    id              uuid primary key default gen_random_uuid(),
    owner_id        text not null default (auth.jwt() ->> 'sub'),
    created_at      timestamptz not null default now(),
    engine          text not null check (engine in ('on_device', 'mock', 'remote')),
    engine_version  text check (char_length(engine_version) <= 64),
    source          text not null check (source in ('camera', 'library')),
    -- top1/top3 = scelta fra i suggerimenti; manual = cercata a mano; none = nessuna scelta.
    outcome         text not null check (outcome in ('top1', 'top3', 'manual', 'none')),
    -- [{"id": "<id catalogo>", "confidence": 0..1}] in ordine, al massimo 3.
    candidates      jsonb not null default '[]'
                    check (jsonb_typeof(candidates) = 'array' and jsonb_array_length(candidates) <= 3),
    chosen_model_id text check (char_length(chosen_model_id) <= 120),
    -- Posizione della scelta nella classifica del motore (1 = primo); null = oltre i primi 50.
    chosen_rank     integer check (chosen_rank between 1 and 50),
    top1_confidence real check (top1_confidence between 0 and 1),
    margin          real check (margin between 0 and 1),
    color           text check (char_length(color) <= 32),
    embedding       extensions.vector(768)
);

create index recognition_feedback_created_idx on public.recognition_feedback (created_at);

alter table public.recognition_feedback enable row level security;
revoke all on public.recognition_feedback from public, anon, authenticated;
grant insert (engine, engine_version, source, outcome, candidates, chosen_model_id, chosen_rank,
              top1_confidence, margin, color, embedding)
      on public.recognition_feedback to authenticated;

create policy "feedback: inserisci le proprie" on public.recognition_feedback
    for insert to authenticated
    with check (owner_id = ((select auth.jwt()) ->> 'sub'));

-- ---------------------------------------------------------------------------
-- Verifiche: chi decide e quanto ci mette Gemini
-- ---------------------------------------------------------------------------
alter table public.card_reviews
    add column ai_latency_ms integer check (ai_latency_ms >= 0),
    add column ai_model      text check (char_length(ai_model) <= 64),
    add column resolved_by   text check (resolved_by in ('ai', 'human'));

-- Come la 0013, più `resolved_by`: se una decisione finale arriva senza (pannello Supabase o
-- pagina di revisione) è stata una persona. La Edge Function scrive 'ai'.
create or replace function private.approve_review() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if new.status = 'approved' and old.status is distinct from 'approved' then
        insert into public.cards (id, owner_id, make, model, year, rarity, color_name, power,
                                  agility, presence, photo_path, spotted_area, captured_at)
        values (new.id, new.owner_id, new.make, new.model, new.year, new.rarity, new.color_name,
                new.power, new.agility, new.presence, new.photo_path, new.spotted_area,
                new.captured_at)
        on conflict (id) do nothing;
    end if;
    if new.status is distinct from old.status and new.status <> 'pending' then
        new.reviewed_at := coalesce(new.reviewed_at, now());
    end if;
    if new.status in ('approved', 'rejected') and old.status is distinct from new.status then
        new.resolved_by := coalesce(new.resolved_by, 'human');
    end if;
    return new;
end $$;

revoke all on function private.approve_review() from public, anon, authenticated;
