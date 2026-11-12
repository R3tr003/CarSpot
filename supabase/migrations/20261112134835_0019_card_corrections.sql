-- CarSpot — 0019: segnalazione "modello sbagliato" su una carta già nel Garage.
--
-- Riusa la verifica della 0013: l'app inserisce in `card_reviews` una riga con `target_card_id`
-- (la carta da correggere) e il modello giusto, già calcolato come una scelta a mano. Foto =
-- quella della carta, già nel bucket. La Edge Function `verify-card` decide come sempre.
-- * Limite: 3 segnalazioni a utente negli ultimi 7 giorni (qualunque esito), una sola aperta
--   per carta, mai sulle ripetizioni, e il modello deve cambiare. Gemello: `CardCorrection` (app).
-- * Niente PE regalati: la carta cambia solo all'approvazione. Allora si applica la differenza
--   fra i PE del nuovo modello e quelli del vecchio (regola dei doppioni della 0009, `CardCopies`):
--   il vecchio come copia fra quelle catturate prima, il nuovo come copia in più di TUTTE quelle
--   del nuovo modello (la correzione arriva dopo: non diventa mai "prima copia" di un modello
--   già in collezione). Le altre copie non si ricalcolano.
-- * Stessa auto (0009 `mark_repeat`): rifiutata se c'è già lo stesso modello nello stesso posto
--   nelle 24 ore intorno allo scatto (sarebbe una ripetizione: due premi per un'auto).

alter table public.card_reviews
    add column target_card_id uuid references public.cards(id) on delete cascade;

-- Conteggio settimanale e "una aperta per carta".
create index card_reviews_target_idx on public.card_reviews(target_card_id)
    where target_card_id is not null;

grant insert (target_card_id) on public.card_reviews to authenticated;

-- Foto nella propria cartella: per una correzione è quella della carta.
alter policy "verifiche: crea le proprie" on public.card_reviews
    with check (owner_id = ((select auth.jwt()) ->> 'sub')
                and photo_path = owner_id || '/' || coalesce(target_card_id, id)::text || '.jpg');

-- PE di una carta con la regola della 0009 (stessa formula di `private.award_card`).
-- `p_captured` null = conta tutte le copie, non solo quelle catturate prima.
create function private.card_xp(p_owner text, p_card uuid, p_make text, p_model text,
                                p_rarity text, p_captured timestamptz) returns integer
language sql stable set search_path = '' as $$
    with base as (
        select case p_rarity when 'Comune' then 20 when 'Rara' then 55
                             when 'Epica' then 130 when 'Leggendaria' then 260 else 0 end as v
    ), copy as (
        select 1 + count(*) as n from public.cards c
         where c.owner_id = p_owner and c.id <> p_card and not c.is_repeat
           and (p_captured is null or c.captured_at < p_captured)
           and private.norm(c.make) = private.norm(p_make)
           and private.norm(c.model) = private.norm(p_model)
    )
    select case when copy.n <= 1 then base.v
                else floor(base.v * 0.25 / power(2, copy.n - 2))::integer end
      from base, copy
$$;

-- Prima dell'inserimento di una correzione: regole, foto della carta, limite settimanale.
create function private.check_correction() returns trigger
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
    if private.norm(v_card.spotted_area) <> '' and exists (
        select 1 from public.cards c
         where c.owner_id = new.owner_id and c.id <> v_card.id
           and private.norm(c.make) = private.norm(new.make)
           and private.norm(c.model) = private.norm(new.model)
           and private.norm(c.spotted_area) = private.norm(v_card.spotted_area)
           and c.captured_at between v_card.captured_at - interval '24 hours'
                                 and v_card.captured_at + interval '24 hours'
    ) then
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

create trigger card_reviews_check_correction before insert on public.card_reviews
    for each row execute function private.check_correction();

-- Differenza di PE (anche negativa); PE e valuta mai sotto zero.
create function private.adjust_reward(p_owner text, p_xp integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
    update public.profiles
       set xp       = greatest(0, xp + p_xp),
           currency = greatest(0, currency + p_xp / 4),
           level    = private.level_for_xp(greatest(0, xp + p_xp))
     where id = p_owner;
end $$;

-- Come la 0014; in più, una correzione approvata cambia la carta e i PE invece di crearne una.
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
            if found then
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
