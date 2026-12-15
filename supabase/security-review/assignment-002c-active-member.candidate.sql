-- Restrictive active-account policies; no new permissions beyond candidate member operations.
begin;
do $guard$
declare t text;
begin
 foreach t in array array['personal_trade_journal','personal_watchlist','personal_trading_plan','personal_alert_rules','saved_content','favourite_brokers','user_notifications'] loop
  execute format('drop policy if exists assignment002c_active_member on public.%I',t);
  execute format('create policy assignment002c_active_member on public.%I as restrictive for all to authenticated using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status=''active'')) with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status=''active''))',t);
 end loop;
end $guard$;
drop policy if exists assignment002c_active_profile on public.profiles;
create policy assignment002c_active_profile on public.profiles as restrictive for update to authenticated
using (status='active' or public.has_permission('users.manage'))
with check (status='active' or public.has_permission('users.manage'));
commit;
