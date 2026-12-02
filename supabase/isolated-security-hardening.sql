-- Review-only hardening for isolated databases. No production application.
begin;
-- Fixed paths for five inspected functions, all using built-ins or qualified types.
alter function public.set_updated_at() set search_path='';
alter function public.is_trusted_backend() set search_path='';
alter function public.news_set_updated_at() set search_path='';
alter function public.content_publish_defaults() set search_path='';
alter function public.block_audit_mutation() set search_path='';
-- Suspended Super Admins must not satisfy the dedicated role helper.
create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.user_roles r join public.profiles p on p.id=r.user_id
 where r.user_id=auth.uid() and r.role_key='super_admin' and p.status='active')
$$;
-- Browser roles cannot create objects in the trusted application schema.
revoke create on schema public from public,anon,authenticated;
-- Preserve explicit authenticated staff RPC calls and their existing permission
-- guards, while removing unneeded anonymous endpoint exposure. Trigger functions
-- are not RPCs: revoke direct execute for both browser roles.
do $hardening$ declare f record; begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=any(array['admin_overview_stats','analytics_breakdown','analytics_feature_popularity','analytics_funnel','analytics_heatmap','analytics_retention','analytics_timeseries','analytics_top_pages','assert_permission','broker_follower_stats','compute_retention_cohorts','content_performance','deliver_notification','get_leaderboard','get_live_visitors','log_admin_action','notification_stats','segment_user_ids','user_analytics_summary']) loop
  execute format('revoke execute on function %s from public,anon',f.signature);
  execute format('grant execute on function %s to authenticated,service_role',f.signature);
 end loop;
 for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=any(array['guard_news_publication','handle_new_user','handle_user_email_change','protect_profile_columns','protect_role_changes','record_editorial_revision']) loop
  execute format('revoke execute on function %s from public,anon,authenticated',f.signature);
 end loop;
end $hardening$;
-- pg_trgm is relocatable; existing indexes retain their operator class OIDs.
-- No application SQL routines call its functions by unqualified name.
create schema if not exists extensions;
alter extension pg_trgm set schema extensions;
commit;
