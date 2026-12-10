begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values ('10000000-0000-4000-8000-000000000131','rpc-audit-0@example.invalid',now(),'{"full_name":"RPC audit fixture"}','{}',now(),now(),'authenticated','authenticated'),('10000000-0000-4000-8000-000000000132','rpc-audit-1@example.invalid',now(),'{"full_name":"RPC audit fixture"}','{}',now(),now(),'authenticated','authenticated'),('10000000-0000-4000-8000-000000000133','rpc-audit-2@example.invalid',now(),'{"full_name":"RPC audit fixture"}','{}',now(),now(),'authenticated','authenticated'),('10000000-0000-4000-8000-000000000134','rpc-audit-3@example.invalid',now(),'{"full_name":"RPC audit fixture"}','{}',now(),now(),'authenticated','authenticated'),('10000000-0000-4000-8000-000000000135','rpc-audit-4@example.invalid',now(),'{"full_name":"RPC audit fixture"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values ('10000000-0000-4000-8000-000000000132','analytics_viewer'),('10000000-0000-4000-8000-000000000133','editor'),('10000000-0000-4000-8000-000000000134','administrator'),('10000000-0000-4000-8000-000000000135','super_admin') on conflict do nothing;
insert into public.notifications(id,title,category,audience,status) values('10000000-0000-4000-8000-000000000139','RPC audit fixture','account','{"type":"user","user_id":"10000000-0000-4000-8000-000000000131"}','draft');
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare s text;begin
 if public.has_role('super_admin') or public.has_permission('users.manage') or public.is_staff() or public.is_super_admin() or cardinality(public.my_permissions())<>0 then raise exception 'anonymous helper privileged';end if;
 foreach s in array array['public.admin_overview_stats(integer)','public.analytics_breakdown(timestamptz,timestamptz,text,integer)','public.analytics_feature_popularity(timestamptz,timestamptz)','public.analytics_funnel(timestamptz,timestamptz)','public.analytics_heatmap(timestamptz,timestamptz)','public.analytics_retention(date,date)','public.analytics_timeseries(timestamptz,timestamptz,text)','public.analytics_top_pages(timestamptz,timestamptz,integer)','public.assert_permission(text)','public.broker_follower_stats()','public.compute_retention_cohorts(text,integer)','public.content_performance(text,date,date,text,integer)','public.deliver_notification(uuid)','public.get_leaderboard(date,date,text,text,text,text,integer,integer)','public.get_live_visitors(integer)','public.log_admin_action(text,text,text,jsonb,text)','public.segment_user_ids(jsonb)','public.user_analytics_summary(uuid)','public.notification_stats(uuid)'] loop
 if has_function_privilege('anon',s,'execute') then raise exception 'anonymous execute on %',s;end if;end loop;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000131',true);
do $audit$ declare v record; begin
 for v in select * from (values ('admin_overview_stats(integer)','select public.admin_overview_stats(150)'),
('analytics_breakdown(timestamptz,timestamptz,text,integer)','select * from public.analytics_breakdown(now()-interval ''1 day'',now(),''country'',2)'),
('analytics_feature_popularity(timestamptz,timestamptz)','select * from public.analytics_feature_popularity(now()-interval ''1 day'',now())'),
('analytics_funnel(timestamptz,timestamptz)','select * from public.analytics_funnel(now()-interval ''1 day'',now())'),
('analytics_heatmap(timestamptz,timestamptz)','select * from public.analytics_heatmap(now()-interval ''1 day'',now())'),
('analytics_retention(date,date)','select * from public.analytics_retention(current_date-1,current_date)'),
('analytics_timeseries(timestamptz,timestamptz,text)','select * from public.analytics_timeseries(now()-interval ''1 day'',now(),''day'')'),
('analytics_top_pages(timestamptz,timestamptz,integer)','select * from public.analytics_top_pages(now()-interval ''1 day'',now(),2)'),
('assert_permission(text)','select public.assert_permission(''users.manage'')'),
('broker_follower_stats()','select * from public.broker_follower_stats()'),
('compute_retention_cohorts(text,integer)','select * from public.compute_retention_cohorts(''week'',2)'),
('content_performance(text,date,date,text,integer)','select * from public.content_performance(''news'',current_date-1,current_date,''views'',2)'),
('deliver_notification(uuid)','select public.deliver_notification(''10000000-0000-4000-8000-000000000139'')'),
('get_leaderboard(date,date,text,text,text,text,integer,integer)','select * from public.get_leaderboard(current_date-1,current_date,''engaged_seconds'',null,null,null,2,0)'),
('get_live_visitors(integer)','select * from public.get_live_visitors(150)'),
('log_admin_action(text,text,text,jsonb,text)','select public.log_admin_action(''fixture'',''fixture'',null,''{}'',''success'')'),
('segment_user_ids(jsonb)','select * from public.segment_user_ids(''{}'')'),
('user_analytics_summary(uuid)','select public.user_analytics_summary(''10000000-0000-4000-8000-000000000131'')')) t(signature,statement) loop
 begin execute v.statement;raise exception 'member RPC unexpectedly accepted: %',v.signature;exception when insufficient_privilege then null;end;
 end loop;
 if public.notification_stats('10000000-0000-4000-8000-000000000139') is not null then raise exception 'member notification stats exposed';end if;
end $audit$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000132',true);
do $$ begin
 perform public.admin_overview_stats(150);perform public.analytics_breakdown(now()-interval '1 day',now(),'country',2);
 if public.has_permission('users.pii') then raise exception 'analytics viewer PII privilege';end if;
 begin perform public.deliver_notification('10000000-0000-4000-8000-000000000139');raise exception 'analytics viewer can deliver';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000133',true);
do $$ begin
 perform public.broker_follower_stats();
 begin perform public.analytics_breakdown(now()-interval '1 day',now(),'country',2);raise exception 'editor analytics escalation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000134',true);
do $$ begin
 if public.deliver_notification('10000000-0000-4000-8000-000000000139')<>1 then raise exception 'admin target delivery failed';end if;
 if public.notification_stats('10000000-0000-4000-8000-000000000139')->>'delivered'<>'1' then raise exception 'admin stats failed';end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000135',true);
do $$ begin
 if not public.is_super_admin() or not public.has_permission('users.manage') then raise exception 'superadmin denied';end if;
 perform public.admin_overview_stats(150);
end $$;
reset role;
update public.profiles set status='suspended' where id='10000000-0000-4000-8000-000000000135';
set local role authenticated;
do $$ begin
 if public.is_super_admin() or public.is_staff() or public.has_role('super_admin') or public.has_permission('users.manage') then raise exception 'suspended superadmin escalation';end if;
 begin perform public.admin_overview_stats(150);raise exception 'suspended superadmin RPC allowed';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
select 'PASS 19 privileged RPC member denials, anonymous grants and helpers, analytics/editor/admin/Super Admin scoped authorization, suspended Super Admin denial' result;