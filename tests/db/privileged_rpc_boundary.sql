-- Explicit tests of retained privileged-function warnings. All records rolled back.
begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000041','rpc-member-fixture@example.invalid',now(),'{"full_name":"RPC Member Fixture"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000042','rpc-admin-fixture@example.invalid',now(),'{"full_name":"RPC Administrator Fixture"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values ('10000000-0000-4000-8000-000000000042','administrator') on conflict do nothing;
set local role anon;
do $test$ begin
 if public.has_permission('analytics.view') or public.has_role('administrator') or public.is_staff() or public.is_super_admin() or cardinality(public.my_permissions())<>0 then raise exception 'Anonymous permission helper exposes privileges';end if;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000041',true);
do $test$ declare statement text;begin
 if public.has_permission('analytics.view') or public.has_role('administrator') or public.is_staff() or public.is_super_admin() then raise exception 'Member received staff permission';end if;
 foreach statement in array array['select public.admin_overview_stats(150)',
'select public.analytics_breakdown(now()-interval ''1 day'',now(),''browser'',10)',
'select public.analytics_feature_popularity(now()-interval ''1 day'',now())',
'select public.analytics_funnel(now()-interval ''1 day'',now())',
'select public.analytics_heatmap(now()-interval ''1 day'',now())',
'select public.analytics_retention(current_date-1,current_date)',
'select public.analytics_timeseries(now()-interval ''1 day'',now(),''day'')',
'select public.analytics_top_pages(now()-interval ''1 day'',now(),10)',
'select public.assert_permission(''analytics.view'')',
'select public.broker_follower_stats()',
'select public.compute_retention_cohorts(''week'',2)',
'select public.content_performance(''article'',current_date-1,current_date,''views'',10)',
'select public.deliver_notification(''10000000-0000-4000-8000-000000000099''::uuid)',
'select public.get_leaderboard(current_date-1,current_date,''score'',null,null,null,10,0)',
'select public.get_live_visitors(150)',
'select public.log_admin_action(''synthetic'',''synthetic'',null,''{}''::jsonb,''success'')',
'select public.segment_user_ids(''{}''::jsonb)',
'select public.user_analytics_summary(''10000000-0000-4000-8000-000000000041''::uuid)'] loop
  begin execute statement; raise exception 'Unexpected privileged RPC success: %',statement;
  exception when insufficient_privilege then null;end;
 end loop;
 if public.notification_stats('10000000-0000-4000-8000-000000000099') is not null then raise exception 'Member notification stats visible';end if;
end $test$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000042',true);
do $test$ begin
 if not public.has_permission('analytics.view') or not public.has_role('administrator') or not public.is_staff() or public.is_super_admin() or not ('analytics.view'=any(public.my_permissions())) then raise exception 'Administrator permission helper regression';end if;
 perform public.assert_permission('analytics.view');
 perform public.analytics_feature_popularity(now()-interval '1 day',now());
 perform public.get_live_visitors(150);
end $test$;
reset role;
update public.profiles set status='suspended' where id='10000000-0000-4000-8000-000000000042';
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000042',true);
do $test$ declare statement text;begin
 if public.has_permission('analytics.view') or public.is_staff() or public.is_super_admin() or cardinality(public.my_permissions())<>0 then raise exception 'Suspended staff permissions remain active';end if;
 foreach statement in array array['select public.admin_overview_stats(150)',
'select public.analytics_breakdown(now()-interval ''1 day'',now(),''browser'',10)',
'select public.analytics_feature_popularity(now()-interval ''1 day'',now())',
'select public.analytics_funnel(now()-interval ''1 day'',now())',
'select public.analytics_heatmap(now()-interval ''1 day'',now())',
'select public.analytics_retention(current_date-1,current_date)',
'select public.analytics_timeseries(now()-interval ''1 day'',now(),''day'')',
'select public.analytics_top_pages(now()-interval ''1 day'',now(),10)',
'select public.assert_permission(''analytics.view'')',
'select public.broker_follower_stats()',
'select public.compute_retention_cohorts(''week'',2)',
'select public.content_performance(''article'',current_date-1,current_date,''views'',10)',
'select public.deliver_notification(''10000000-0000-4000-8000-000000000099''::uuid)',
'select public.get_leaderboard(current_date-1,current_date,''score'',null,null,null,10,0)',
'select public.get_live_visitors(150)',
'select public.log_admin_action(''synthetic'',''synthetic'',null,''{}''::jsonb,''success'')',
'select public.segment_user_ids(''{}''::jsonb)',
'select public.user_analytics_summary(''10000000-0000-4000-8000-000000000041''::uuid)'] loop
  begin execute statement; raise exception 'Suspended staff privileged RPC success: %',statement;
  exception when insufficient_privilege then null;end;
 end loop;
 if public.notification_stats('10000000-0000-4000-8000-000000000099') is not null then raise exception 'Suspended notification stats visible';end if;
end $test$;
reset role;
rollback;
select 'PASS 18 privileged RPC denials each for member and suspended staff, notification stats null, anonymous helpers and authorized admin reads';
