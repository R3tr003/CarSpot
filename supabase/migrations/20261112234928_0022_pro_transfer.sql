-- CarSpot Pro: evento TRANSFER di RevenueCat (acquisti passati da un account a un altro, es.
-- "Ripristina acquisti" con un altro utente Clerk). Sposta gli abbonamenti e ricalcola is_pro.
create or replace function public.transfer_pro_subscriptions(p_from text[], p_to text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not exists (select 1 from public.profiles where id = p_to) then
        return;
    end if;
    update private.pro_subscriptions set user_id = p_to, updated_at = now()
    where user_id = any(p_from) and user_id <> p_to;
    update public.profiles p
    set is_pro = exists (
        select 1 from private.pro_subscriptions s
        where s.user_id = p.id and s.is_active and (s.expires_at is null or s.expires_at > now())
    )
    where p.id = any(p_from) or p.id = p_to;
end;
$$;

revoke all on function public.transfer_pro_subscriptions(text[], text) from public, anon, authenticated;
grant execute on function public.transfer_pro_subscriptions(text[], text) to service_role;
