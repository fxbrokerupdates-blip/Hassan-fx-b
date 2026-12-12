-- Isolated development: aggregate-only directory dashboard for existing authorized administrators.
begin;
grant select(state,last_checked) on fx_news_evidence.directory_plan to authenticated;
grant select(fetched_count,accepted_count,new_domains,completed_at) on fx_news_evidence.directory_batches to authenticated;
create policy directory_plan_admin_metrics on fx_news_evidence.directory_plan for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
create policy directory_batches_admin_metrics on fx_news_evidence.directory_batches for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
create or replace function public.news_engine_bulk_health()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare plan jsonb; batches jsonb;
begin
if auth.uid() is null or not (coalesce(public.has_permission('sources.manage'),false) or coalesce(public.has_permission('health.view'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
select jsonb_build_object('total',count(state),'completed',count(state) filter(where state='complete'),'pending',count(state) filter(where state='pending'),'retry',count(state) filter(where state='retry'),'restricted',count(state) filter(where state='restricted'),'skipped',count(state) filter(where state='skipped'),'last_checked',max(last_checked)) into plan from fx_news_evidence.directory_plan;
select jsonb_build_object('batches',count(fetched_count),'retrieved',coalesce(sum(fetched_count),0),'accepted',coalesce(sum(accepted_count),0),'new_domains',coalesce(sum(new_domains),0),'last_completed',max(completed_at)) into batches from fx_news_evidence.directory_batches;
return jsonb_build_object('plan',plan,'batches',batches);
end $fn$;
revoke all on function public.news_engine_bulk_health() from public,anon,authenticated;
grant execute on function public.news_engine_bulk_health() to authenticated;
commit;
-- Activate only in the isolated database after the Edge function has passed authenticated and unauthorized live checks.
select cron.schedule('fx-news-directory-discovery-v2','7,37 * * * *','select fx_news_evidence.discover_directory_next()') where not exists(select 1 from cron.job where jobname='fx-news-directory-discovery-v2');
