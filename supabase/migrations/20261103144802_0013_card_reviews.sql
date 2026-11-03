-- CarSpot — 0013: verifica delle carte scelte a mano ("Nessuna di queste" → modello dal catalogo).
--
-- Flusso: l'app carica la foto anonimizzata nel bucket `spots` (`<sub>/<id>.jpg`, policy della
-- 0004) e inserisce una riga `pending` con la carta già calcolata (rarità e statistiche come per
-- una cattura normale). La Edge Function `verify-card` chiede a Gemini se la foto mostra davvero
-- quel modello e mette lo stato: `approved`, `rejected` o `needs_review` (coda di revisione a mano,
-- dal pannello Supabase). Finché non è `approved` il giocatore non riceve niente: all'ok il trigger
-- crea la carta in `public.cards` con lo stesso id, i trigger delle carte assegnano i punti e
-- l'app la riceve col pull normale.
--
-- * Il client legge solo le proprie righe e ne inserisce solo le colonne della carta: lo stato e
--   l'esito dell'IA li scrive solo la service role (Edge Function) o l'amministratore.
-- * Un'approvazione ripetuta non duplica nulla: `on conflict (id) do nothing` sulla carta.

create table public.card_reviews (
    id               uuid primary key,   -- diventa l'id della carta all'approvazione
    owner_id         text not null default (auth.jwt() ->> 'sub')
                     references public.profiles(id) on delete cascade,
    make             text not null,
    model            text not null,
    catalog_model_id text,
    year             integer,
    rarity           text not null check (rarity in ('Comune', 'Rara', 'Epica', 'Leggendaria')),
    color_name       text,
    power            integer not null check (power between 0 and 100),
    agility          integer not null check (agility between 0 and 100),
    presence         integer not null check (presence between 0 and 100),
    photo_path       text not null,
    spotted_area     text,
    captured_at      timestamptz not null,
    status           text not null default 'pending'
                     check (status in ('pending', 'approved', 'rejected', 'needs_review')),
    ai_verdict       text,
    ai_confidence    real,
    ai_detected      text,
    reviewed_at      timestamptz,
    created_at       timestamptz not null default now()
);

-- L'indice composto copre anche la FK su owner_id; il secondo serve alla coda manuale.
create index card_reviews_owner_created_idx on public.card_reviews(owner_id, created_at);
create index card_reviews_queue_idx on public.card_reviews(created_at) where status = 'needs_review';

alter table public.card_reviews enable row level security;
revoke all on public.card_reviews from public, anon, authenticated;
grant select on public.card_reviews to authenticated;
grant insert (id, owner_id, make, model, catalog_model_id, year, rarity, color_name, power,
              agility, presence, photo_path, spotted_area, captured_at)
      on public.card_reviews to authenticated;

create policy "verifiche: leggi le proprie" on public.card_reviews for select to authenticated
    using (owner_id = ((select auth.jwt()) ->> 'sub'));
-- La foto deve stare nella propria cartella del bucket `spots`.
create policy "verifiche: crea le proprie" on public.card_reviews for insert to authenticated
    with check (owner_id = ((select auth.jwt()) ->> 'sub')
                and photo_path = owner_id || '/' || id::text || '.jpg');

-- All'approvazione (IA o revisione a mano) nasce la carta: i suoi trigger danno i punti.
create function private.approve_review() returns trigger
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
    return new;
end $$;

create trigger card_reviews_approve before update of status on public.card_reviews
    for each row execute function private.approve_review();

revoke all on function private.approve_review() from public, anon, authenticated;
