begin;
create table fx_macro.collection_control(singleton boolean primary key default true check(singleton), enabled boolean not null default true, changed_at timestamptz not null default now(), changed_by uuid);
insert into fx_macro.collection_control(singleton) values(true);
alter table fx_macro.collection_control enable row level security;
revoke all on fx_macro.collection_control from public,anon,authenticated,service_role;
create or replace function fx_macro.run_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j record;
begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select series_code,year_start,year_end into j from fx_macro.jobs where not superseded and next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_wdi(j.series_code,j.year_start,j.year_end);
end $fn$;
create or replace function fx_macro.run_bis_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare m text;
begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select mode into m from fx_macro.bis_jobs where next_due<=now() and mode<>'backfill' order by next_due,mode limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_bis(m);
end $fn$;
create function fx_macro.admin_set_collection(p_enabled boolean) returns boolean language plpgsql security definer set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) or p_enabled is null then raise exception 'Permission denied' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(719000992) then raise exception 'Collection in progress; retry after current job finishes' using errcode='55000';end if;
update fx_macro.collection_control set enabled=p_enabled,changed_at=now(),changed_by=auth.uid() where singleton;
return found;end $fn$;
create function public.macro_admin_set_collection(p_enabled boolean) returns boolean language sql security invoker set search_path=pg_catalog as $$select fx_macro.admin_set_collection(p_enabled)$$;
create or replace function fx_macro.admin_health() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not(coalesce(public.has_permission('health.view'),false) or coalesce(public.has_permission('jobs.manage'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
return jsonb_build_object(
'observations',(select count(*) from public.macro_observations),
'economies',(select count(distinct o.area) from public.macro_observations o join fx_macro.economies e using(area) where e.kind<>'regional_aggregate'),
'target_indicators',(select count(*) from fx_macro.indicators where target),
'data_indicators',(select count(distinct o.indicator) from public.macro_observations o join fx_macro.indicators i on i.key=o.indicator and i.target),
'revisions',(select count(*) from fx_macro.revisions),
'database_bytes',pg_database_size(current_database()),'capacity_bytes',350000000,
'collection_enabled',(select enabled from fx_macro.collection_control where singleton),
'can_retry',coalesce(public.has_permission('jobs.manage'),false),
'jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'last_success',j.last_success,'next_due',j.next_due,'stored',j.stored_rows,'attempts',j.attempts) order by j.series_code),'[]') from fx_macro.jobs j join fx_macro.series s using(series_code) where not j.superseded),
'bis_jobs',(select coalesce(jsonb_agg(jsonb_build_object('mode',mode,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',case when isfinite(next_due) then next_due else null end,'attempts',attempts,'status',last_status) order by mode),'[]') from fx_macro.bis_jobs),
'recent_revisions',(select coalesce(jsonb_agg(to_jsonb(x) order by x.detected_at desc),'[]') from (select provider,area,indicator,period,previous_value,new_value,detected_at from fx_macro.revisions order by detected_at desc limit 30)x));
end $fn$;
revoke all on function fx_macro.run_due(),fx_macro.run_bis_due(),fx_macro.admin_set_collection(boolean),public.macro_admin_set_collection(boolean),fx_macro.admin_health() from public,anon,authenticated,service_role;
grant execute on function fx_macro.admin_set_collection(boolean),public.macro_admin_set_collection(boolean),fx_macro.admin_health() to authenticated;
commit;