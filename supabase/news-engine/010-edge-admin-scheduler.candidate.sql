-- Expose health and pause only to authorized administrative accounts.
grant select(enabled) on fx_news_evidence.edge_config to authenticated;
grant update(enabled) on fx_news_evidence.edge_config to authenticated;
create policy edge_config_admin_read on fx_news_evidence.edge_config for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('jobs.manage')) or (select public.has_permission('health.view')) or (select public.has_permission('sources.manage'))));
create policy edge_config_admin_pause on fx_news_evidence.edge_config for update to authenticated using ((select auth.uid()) is not null and (select public.has_permission('jobs.manage'))) with check ((select auth.uid()) is not null and (select public.has_permission('jobs.manage')) and not enabled);
grant select(endpoint,approved,last_status,last_success,last_checked,valid_items,next_due,failures) on fx_news_evidence.edge_sources to authenticated;
create policy edge_sources_admin_read on fx_news_evidence.edge_sources for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view')) or (select public.has_permission('jobs.manage'))));
create or replace function public.news_engine_edge_health()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare running boolean; rows jsonb;
begin
if auth.uid() is null or not (coalesce(public.has_permission('sources.manage'),false) or coalesce(public.has_permission('health.view'),false) or coalesce(public.has_permission('jobs.manage'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
select enabled into running from fx_news_evidence.edge_config;
select coalesce(jsonb_agg(jsonb_build_object('endpoint',endpoint,'approved',approved,'status',last_status,'last_success',last_success,'last_checked',last_checked,'valid_items',valid_items,'next_due',next_due,'failures',failures) order by endpoint),'[]'::jsonb) into rows from fx_news_evidence.edge_sources;
return jsonb_build_object('enabled',running,'sources',rows);
end $fn$;
create or replace function public.news_engine_edge_pause()
returns boolean language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
update fx_news_evidence.edge_config set enabled=false where enabled=true;
return exists(select 1 from fx_news_evidence.edge_config where not enabled);
end $fn$;
revoke all on function public.news_engine_edge_health(),public.news_engine_edge_pause() from public,anon,authenticated;
grant execute on function public.news_engine_edge_health(),public.news_engine_edge_pause() to authenticated;
-- Configuration remains disabled on a fresh install until explicitly authorized.
select cron.schedule('fx-news-safe-collector-candidate','*/15 * * * *','select fx_news_evidence.invoke_edge_collector()');
