-- Review-only candidate; NOT an automatic migration. Run solely on isolated recovery copy after approval.
-- Preserve RPC ACLs and permission predicates. No production records/configuration included.
begin;
do $guard$
begin
  if has_schema_privilege('anon','public','CREATE') or has_schema_privilege('authenticated','public','CREATE') then
    raise exception 'Untrusted CREATE on application schema; review before proceeding';
  end if;
end $guard$;

-- Ensure temporary relations are resolved last. Keep public in path for existing
-- qualified and unqualified application references; public CREATE is restricted.
alter function public.admin_overview_stats(integer) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_breakdown(timestamptz,timestamptz,text,integer) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_feature_popularity(timestamptz,timestamptz) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_funnel(timestamptz,timestamptz) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_heatmap(timestamptz,timestamptz) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_retention(date,date) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_timeseries(timestamptz,timestamptz,text) set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_top_pages(timestamptz,timestamptz,integer) set search_path = pg_catalog, public, pg_temp;
alter function public.assert_permission(text) set search_path = pg_catalog, public, pg_temp;
alter function public.broker_follower_stats() set search_path = pg_catalog, public, pg_temp;
alter function public.compute_retention_cohorts(text,integer) set search_path = pg_catalog, public, pg_temp;
alter function public.content_performance(text,date,date,text,integer) set search_path = pg_catalog, public, pg_temp;
alter function public.deliver_notification(uuid) set search_path = pg_catalog, public, pg_temp;
alter function public.get_leaderboard(date,date,text,text,text,text,integer,integer) set search_path = pg_catalog, public, pg_temp;
alter function public.get_live_visitors(integer) set search_path = pg_catalog, public, pg_temp;
alter function public.has_permission(text) set search_path = pg_catalog, pg_temp;
alter function public.is_staff() set search_path = pg_catalog, pg_temp;
alter function public.is_super_admin() set search_path = pg_catalog, pg_temp;
alter function public.log_admin_action(text,text,text,jsonb,text) set search_path = pg_catalog, public, pg_temp;
alter function public.my_permissions() set search_path = pg_catalog, pg_temp;
alter function public.notification_stats(uuid) set search_path = pg_catalog, pg_temp;
alter function public.segment_user_ids(jsonb) set search_path = pg_catalog, public, pg_temp;
alter function public.user_analytics_summary(uuid) set search_path = pg_catalog, public, pg_temp;
-- Nested privileged helpers use application relations too.
alter function public.ensure_today_rollup() set search_path = pg_catalog, public, pg_temp;
alter function public.analytics_rollup_day(date) set search_path = pg_catalog, public, pg_temp;
alter function public.refresh_engagement_scores() set search_path = pg_catalog, public, pg_temp;

-- Align the role helper with the active-account requirement of has_permission,
-- is_staff and is_super_admin. CREATE OR REPLACE preserves existing ACLs.
create or replace function public.has_role(p_role text)
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp
as $fn$
  select exists (
    select 1 from public.user_roles ur
    join public.profiles p on p.id=ur.user_id and p.status='active'
    where ur.user_id=auth.uid() and ur.role_key=p_role
  )
$fn$;

-- Protect both sides of a role change; keep existing trusted backend and
-- super-admin behavior. Explicitly return OLD for DELETE and NEW otherwise.
create or replace function public.protect_role_changes()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $fn$
begin
  if not public.is_trusted_backend() then
    if not public.is_super_admin() then
      if tg_op <> 'INSERT' then
        if old.role_key in ('super_admin','administrator') then
          raise exception 'Protected role change requires Super Admin' using errcode='42501';
        end if;
      end if;
      if tg_op <> 'DELETE' then
        if new.role_key in ('super_admin','administrator') then
          raise exception 'Protected role change requires Super Admin' using errcode='42501';
        end if;
      end if;
    end if;
    if tg_op <> 'INSERT' then
      if old.user_id=auth.uid() and old.role_key='super_admin' then
        if tg_op='DELETE' then
          raise exception 'You cannot remove your own Super Admin role' using errcode='42501';
        elsif new.user_id is distinct from old.user_id or new.role_key is distinct from old.role_key then
          raise exception 'You cannot remove your own Super Admin role' using errcode='42501';
        end if;
      end if;
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $fn$;
commit;
