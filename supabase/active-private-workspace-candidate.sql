begin;
-- Private workspace cannot be accessed using a stale suspended-account session.
do $policy$
declare t text;
begin
 foreach t in array array['personal_trade_journal','personal_watchlist','personal_trading_plan','saved_content','user_collections','collection_items','favourite_brokers','notification_preferences','user_notifications'] loop
 execute format('create policy active_private_member on public.%I as restrictive for all to authenticated using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status=''active'')) with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status=''active''))',t);
 end loop;
end $policy$;
create or replace function public.has_role(p_role text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.user_roles r join public.profiles p on p.id=r.user_id and p.status='active' where r.user_id=auth.uid() and r.role_key=p_role)
$$;
commit;
