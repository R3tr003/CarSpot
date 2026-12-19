-- CarSpot — 0024: i punti delle carte li decide il server (serviranno alle classifiche, ADR 0003).
--
-- * Rarità: il valore inviato dall'app si ignora, si legge dal catalogo. Stessa scelta di
--   `CatalogMatcher` + `CatalogIndex.catalogRarity` (versione per nome o alias, con gli anni più
--   vicini; poi il modello col nome più lungo). Tre differenze, solo dove l'app non trova la versione:
--     - una marca con più righe (Range Rover, anche alias di Land Rover) si cerca in tutte;
--     - modello noto ma versione sconosciuta = rarità della versione base (come `assess_review`);
--     - fuori dal catalogo attivo = Comune.
--   Marca e modello restano quelli inviati. Le carte da `approve_review` hanno già la rarità del
--   modello scelto per id (0020): non si ricalcola per nome (la 500 del 1957 e quella del 2007).
-- * Limite: 50 carte premiate per utente nelle ultime 24 ore (`created_at`, ora del server). Oltre,
--   la carta si salva con 0 PE. Ripetizioni e doppioni da 0 PE non consumano il limite; la carta
--   oltre il limite conta come copia per i doppioni (0009), come ogni carta in collezione.
-- * Carte non cancellabili dal client: cancellare e reinserire ripagava i punti. L'eliminazione
--   dell'account passa dalla service role.
-- Gemelli lato client: CardCopies e CaptureViewModel. Le costanti vanno cambiate in coppia.

-- Solo server: nessun grant di insert al client. Le carte di prima restano null.
alter table public.cards add column rewarded boolean;
comment on column public.cards.rewarded is
    'true = premiata; false = 0 PE per il limite di 50 in 24 ore; null = nessun premio previsto (ripetizione, doppione da 0 PE) o carta precedente alla 0024';

revoke delete on public.cards from authenticated;
drop policy "carte: elimina le proprie" on public.cards;

-- Come `CatalogText.normalize`: minuscole, senza accenti, `-` e `_` come spazi, spazi compressi.
create function private.catalog_key(p text) returns text
language sql immutable set search_path = '' as $$
    select btrim(regexp_replace(
        lower(regexp_replace(normalize(coalesce(p, ''), NFD), '[̀-ͯ]', '', 'g')),
        '[-_\s]+', ' ', 'g'))
$$;

-- `greatest` ignora i null: estremi (o anno) mancanti = distanza 0, come nell'app.
create function private.catalog_rarity(p_make text, p_model text, p_year integer) returns text
language sql stable set search_path = '' as $$
    with q as (
        select private.catalog_key(p_make) as make, private.catalog_key(p_model) as model
    ), models as (
        select m.*, q.model as wanted
          from q
          join public.car_makes k on k.deleted_at is null
           and q.make in (select private.catalog_key(n) from unnest(k.name || k.aliases) n)
          join public.car_models m on m.make_id = k.id and m.deleted_at is null
         where q.model <> ''
    ), by_variant as (
        select v.rarity
          from models m
          join public.car_variants v on v.model_id = m.id and v.deleted_at is null
         where m.wanted in (select private.catalog_key(n) from unnest(v.name || v.aliases) n)
         order by greatest(coalesce(v.year_start, m.year_start) - p_year,
                           p_year - coalesce(v.year_end, m.year_end), 0),
                  m.popularity desc, v.id collate "C"
         limit 1
    ), by_model as (
        select b.rarity
          from models m
          join public.car_variants b on b.model_id = m.id and b.is_base and b.deleted_at is null
         cross join lateral (
               select max(length(private.catalog_key(n))) as len
                 from unnest(m.name || m.aliases) n
                where m.wanted = private.catalog_key(n)
                   or starts_with(m.wanted, private.catalog_key(n) || ' ')) hit
         where hit.len > 0
         order by hit.len desc,
                  greatest(m.year_start - p_year, p_year - m.year_end, 0),
                  m.popularity desc, m.id collate "C"
         limit 1
    )
    select coalesce((select rarity from by_variant), (select rarity from by_model), 'Comune')
$$;

-- Dopo `cards_mark_repeat` (i trigger partono in ordine di nome): qui `is_repeat` è definitivo.
create function private.rate_card() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    -- Dentro un altro trigger = carta creata da `approve_review`, con la rarità già decisa.
    if pg_trigger_depth() = 1 then
        new.rarity := private.catalog_rarity(new.make, new.model, new.year);
    end if;
    new.rewarded := null;
    if new.is_repeat then
        return new;
    end if;
    -- Un invio alla volta per utente: invii paralleli non superano il limite.
    perform pg_advisory_xact_lock(hashtextextended('cards_reward|' || new.owner_id, 0));
    if private.card_xp(new.owner_id, new.id, new.make, new.model, new.rarity, null) > 0 then
        new.rewarded := (select count(*) from public.cards c
                          where c.owner_id = new.owner_id and c.rewarded
                            and c.created_at > now() - interval '24 hours') < 50;
    end if;
    return new;
end $$;

create trigger cards_rate before insert on public.cards
    for each row execute function private.rate_card();

-- Paga dopo l'inserimento: una riga scartata da `on conflict do nothing` non paga.
create or replace function private.award_card() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if new.rewarded then
        perform private.grant_reward(new.owner_id,
            private.card_xp(new.owner_id, new.id, new.make, new.model, new.rarity, null));
    end if;
    return null;
end $$;

-- Come la 0020; in più, correggere una carta oltre il limite non dà né toglie PE mai dati.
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
                if v_card.rewarded is distinct from false then
                    perform private.adjust_reward(new.owner_id,
                        private.card_xp(new.owner_id, v_card.id, new.make, new.model, new.rarity, null)
                        - private.card_xp(new.owner_id, v_card.id, v_card.make, v_card.model,
                                          v_card.rarity, v_card.captured_at));
                end if;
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
