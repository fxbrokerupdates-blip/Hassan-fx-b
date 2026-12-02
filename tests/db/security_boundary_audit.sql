-- Read-only security inventory for the isolated stack; no production changes.
begin read only;
do $audit$
declare t text; sig text; r text;
begin
 foreach t in array array['profiles','user_roles','role_permissions','user_feature_access','user_notifications','saved_content','user_collections','collection_items','personal_trade_journal','personal_watchlist','personal_alert_rules','personal_trading_plan','ai_attempt_reservations','ib_directory_profiles','ib_partnership_requests'] loop
  if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=t and c.relrowsecurity) then
   raise exception 'Expected RLS missing on %',t;
  end if;
 end loop;
 foreach t in array array['personal_trade_journal','personal_watchlist','personal_alert_rules','personal_trading_plan','ai_attempt_reservations'] loop
  foreach r in array array['SELECT','INSERT','UPDATE','DELETE'] loop
   if has_table_privilege('anon','public.'||t,r) then raise exception 'Unexpected anonymous grant on %: %',t,r;end if;
  end loop;
 end loop;
 foreach sig in array array['public.reserve_ai_attempt(uuid,boolean)','public.ai_quota_status(uuid)'] loop
  if has_function_privilege('anon',sig,'EXECUTE') or has_function_privilege('authenticated',sig,'EXECUTE') or not has_function_privilege('service_role',sig,'EXECUTE') then raise exception 'Private quota RPC grants invalid: %',sig;end if;
 end loop;
 if has_function_privilege('anon','public.replace_member_roles(uuid,text[])','EXECUTE') then raise exception 'Anonymous role replacement exposed';end if;
end;
$audit$;
rollback;
select 'PASS protected-table RLS, anonymous trader/quota grants and private RPC boundary inventory';
