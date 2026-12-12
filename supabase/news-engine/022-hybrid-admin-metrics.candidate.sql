begin;
create table fx_news_evidence.hybrid_metrics(singleton boolean primary key default true check(singleton),data jsonb not null,updated_at timestamptz not null default now());
alter table fx_news_evidence.hybrid_metrics enable row level security;
revoke all on fx_news_evidence.hybrid_metrics from public,anon,authenticated,service_role;
grant select(data,updated_at) on fx_news_evidence.hybrid_metrics to authenticated;
create policy hybrid_metrics_admin on fx_news_evidence.hybrid_metrics for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
create function fx_news_evidence.refresh_hybrid_metrics() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x jsonb;
begin
select jsonb_build_object(
 'attribution','Data: The GDELT Project (https://www.gdeltproject.org/)',
 'directory_domains',(select count(*) from fx_news_evidence.organizations),
 'triaged_domains',(select count(*) from fx_news_evidence.candidate_review_queue),
 'pending_rights_review',(select count(*) from fx_news_evidence.candidate_review_queue where state in ('identity_feed_rights_review','aggregator_observed_rights_review')),
 'approved_endpoints',(select count(*) from fx_news_evidence.edge_sources where approved),
 'direct_recent_organizations',(select count(distinct r.organization) from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) where e.approved and r.commercial_use_approved and r.verification_status='verified' and e.last_success>now()-interval '24 hours' and e.valid_items>0),
 'aggregator_domains',(select count(distinct domain) from fx_news_evidence.aggregator_articles),
 'aggregator_recent_domains',(select count(distinct domain) from fx_news_evidence.aggregator_articles where last_received>now()-interval '24 hours'),
 'aggregator_records',(select count(*) from fx_news_evidence.aggregator_articles),
 'gkg_successful_batches',(select count(*) from fx_news_evidence.gkg_runs),
 'gkg_scanned',(select coalesce(sum(scanned),0) from fx_news_evidence.gkg_runs),
 'gkg_bytes',(select coalesce(sum(compressed_bytes),0) from fx_news_evidence.gkg_runs),
 'doc_http',(select last_status from fx_news_evidence.aggregator_state where singleton),
 'doc_last_success',(select last_success from fx_news_evidence.aggregator_state where singleton),
 'gkg_last_success',(select last_success from fx_news_evidence.gkg_state where singleton),
 'published',(select count(*) from public.news_articles where status='published' and not is_sample),
 'editorial_pending',(select count(*) from public.news_articles where status='pending_review' and not is_sample),
 'database_bytes',pg_database_size(current_database())
) into x;
insert into fx_news_evidence.hybrid_metrics(singleton,data) values(true,x) on conflict(singleton) do update set data=excluded.data,updated_at=now();
return x;
end $fn$;
create function public.news_engine_hybrid_health() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x jsonb;
begin
if auth.uid() is null or not (coalesce(public.has_permission('sources.manage'),false) or coalesce(public.has_permission('health.view'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
select data||jsonb_build_object('metrics_at',updated_at) into x from fx_news_evidence.hybrid_metrics limit 1;
return x;
end $fn$;
revoke all on function fx_news_evidence.refresh_hybrid_metrics() from public,anon,authenticated,service_role;
revoke all on function public.news_engine_hybrid_health() from public,anon,authenticated;
grant execute on function public.news_engine_hybrid_health() to authenticated;
commit;
select cron.schedule('fx-news-hybrid-metrics','*/10 * * * *','select fx_news_evidence.refresh_hybrid_metrics()') where not exists(select 1 from cron.job where jobname='fx-news-hybrid-metrics');
select fx_news_evidence.refresh_hybrid_metrics();