begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000111','workspace-boundary-a@example.invalid',now(),'{"full_name":"Workspace Boundary A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000112','workspace-boundary-b@example.invalid',now(),'{"full_name":"Workspace Boundary B"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values('10000000-0000-4000-8000-000000000111','editor') on conflict do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000111',true);
insert into public.personal_watchlist(user_id,symbol) values(auth.uid(),'EURUSD');
insert into public.personal_trading_plan(user_id,account_currency,account_balance,max_risk_pct) values(auth.uid(),'USD',100,1);
insert into public.user_collections(user_id,name) values(auth.uid(),'Isolated workspace fixture');
do $$ begin
 if not public.has_role('editor') or not public.has_permission('brokers.manage') then raise exception 'editor role denied';end if;
 if (select count(*) from public.personal_watchlist)<>1 or (select count(*) from public.personal_trading_plan)<>1 or (select count(*) from public.user_collections)<>1 then raise exception 'active owner denied';end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000112',true);
do $$ begin
 if exists(select 1 from public.personal_watchlist) or exists(select 1 from public.personal_trading_plan) or exists(select 1 from public.user_collections) then raise exception 'cross-account data leak';end if;
 if public.has_permission('brokers.manage') or public.is_staff() then raise exception 'member privileged';end if;
 begin perform public.admin_overview_stats(150);raise exception 'member admin stats allowed';exception when insufficient_privilege then null;end;
 begin perform public.user_analytics_summary('10000000-0000-4000-8000-000000000111');raise exception 'member analytics allowed';exception when insufficient_privilege then null;end;
 begin perform public.segment_user_ids('{}');raise exception 'member segment enumeration allowed';exception when insufficient_privilege then null;end;
 begin perform public.deliver_notification('10000000-0000-4000-8000-000000000113');raise exception 'member notification allowed';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.profiles set status='suspended' where id='10000000-0000-4000-8000-000000000111';
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000111',true);
do $$ begin
 if public.has_role('editor') or public.has_permission('brokers.manage') or public.is_staff() or public.is_super_admin() or cardinality(public.my_permissions())<>0 then raise exception 'suspended role still privileged';end if;
 if exists(select 1 from public.personal_watchlist) or exists(select 1 from public.personal_trading_plan) or exists(select 1 from public.user_collections) or exists(select 1 from public.notification_preferences) then raise exception 'suspended private access';end if;
 begin insert into public.personal_watchlist(user_id,symbol) values(auth.uid(),'GBPUSD');raise exception 'suspended mutation allowed';exception when insufficient_privilege then null;end;
 update public.personal_trading_plan set account_balance=200;
 if found then raise exception 'suspended plan edit allowed';end if;
end $$;
reset role;
rollback;
select 'PASS active editor, cross-account, member RPC denial, suspended role and private workspace restrictions' result;