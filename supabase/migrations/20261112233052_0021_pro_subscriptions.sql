-- CarSpot Pro: stato dell'abbonamento scritto solo dal server, dal webhook RevenueCat
-- (Edge Function revenuecat-webhook; in origine Superwall, sostituito il 2026-11-13). L'app legge `profiles.is_pro` (es. anello oro sugli
-- avatar degli altri); nessun client può scriverlo.

alter table public.profiles add column is_pro boolean not null default false;
-- Nessun grant di insert/update su is_pro: restano quelli di username/onboarded_at.

-- Un abbonamento per riga (id = original transaction id). `sequence` (istante dell'evento) ordina gli
-- eventi: uno più vecchio arrivato in ritardo non sovrascrive uno più nuovo.
create table private.pro_subscriptions (
    subscription_id text primary key,
    user_id         text not null references public.profiles(id) on delete cascade,
    product_id      text not null,
    is_active       boolean not null,
    expires_at      timestamptz,
    sequence        bigint not null,
    environment     text not null,
    updated_at      timestamptz not null default now()
);
create index pro_subscriptions_user_idx on private.pro_subscriptions(user_id);
alter table private.pro_subscriptions enable row level security;  -- nessuna policy: solo service role

-- Applica lo stato di un abbonamento e ricalcola is_pro dei proprietari coinvolti (anche quello
-- precedente, se l'abbonamento è passato a un altro utente). false = profilo inesistente.
create or replace function public.apply_pro_subscription(
    p_user_id text, p_subscription_id text, p_product_id text, p_is_active boolean,
    p_expires_at timestamptz, p_sequence bigint, p_environment text
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    previous_owner text;
begin
    if not exists (select 1 from public.profiles where id = p_user_id) then
        return false;
    end if;

    select user_id into previous_owner
    from private.pro_subscriptions where subscription_id = p_subscription_id;

    insert into private.pro_subscriptions as s
        (subscription_id, user_id, product_id, is_active, expires_at, sequence, environment)
    values
        (p_subscription_id, p_user_id, p_product_id, p_is_active, p_expires_at, p_sequence, p_environment)
    on conflict (subscription_id) do update
        set user_id = excluded.user_id,
            product_id = excluded.product_id,
            is_active = excluded.is_active,
            expires_at = excluded.expires_at,
            sequence = excluded.sequence,
            environment = excluded.environment,
            updated_at = now()
        where s.sequence < excluded.sequence;

    update public.profiles p
    set is_pro = exists (
        select 1 from private.pro_subscriptions s
        where s.user_id = p.id and s.is_active and (s.expires_at is null or s.expires_at > now())
    )
    where p.id in (p_user_id, previous_owner);

    return true;
end;
$$;

revoke all on function public.apply_pro_subscription(text, text, text, boolean, timestamptz, bigint, text)
    from public, anon, authenticated;
grant execute on function public.apply_pro_subscription(text, text, text, boolean, timestamptz, bigint, text)
    to service_role;
