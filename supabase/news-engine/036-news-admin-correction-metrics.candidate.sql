CREATE OR REPLACE FUNCTION fx_news_evidence.refresh_hybrid_metrics()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 'database_bytes',pg_database_size(current_database()),
 'probe_inventory',(select count(*) from fx_news_evidence.candidate_probes),
 'probe_inspected',(select count(*) from fx_news_evidence.candidate_probes where checked_at is not null),
 'probe_feed_review',(select count(*) from fx_news_evidence.candidate_probes where state='feed_review'),
 'probe_retry',(select count(*) from fx_news_evidence.candidate_probes where state='retry'),
 'probe_restricted',(select count(*) from fx_news_evidence.candidate_probes where state='restricted'),
 'probe_host_configured',(select probe_host_hash is not null from fx_news_evidence.edge_config where singleton),
 'probe_host_daily_count',(select case when probe_host_day=(now() at time zone 'UTC')::date then probe_host_daily_count else 0 end from fx_news_evidence.edge_config where singleton),
 'auto_approved',(select count(*) from fx_news_evidence.auto_reporting_attempts where state='approved'),
 'auto_review',(select count(*) from fx_news_evidence.auto_reporting_attempts where state='review'),
 'event_candidate_clusters',(select count(*) from fx_news_evidence.direct_event_candidates),
 'aggregator_candidate_clusters',(select count(*) from fx_news_evidence.aggregator_event_candidates),
 'correction_count',(select count(*) from fx_news_evidence.article_corrections),
 'aggregator_7d_domains',(select count(distinct domain) from fx_news_evidence.aggregator_articles where last_received>now()-interval '7 days')
) into x;
insert into fx_news_evidence.hybrid_metrics(singleton,data) values(true,x) on conflict(singleton) do update set data=excluded.data,updated_at=now();
return x;
end $function$
;
revoke all on function fx_news_evidence.refresh_hybrid_metrics() from public,anon,authenticated,service_role;
create policy editorial_correction_read on fx_news_evidence.article_corrections for select to authenticated using(auth.uid() is not null and public.has_permission('news.edit'));
grant select on fx_news_evidence.article_corrections to authenticated;
create function public.news_engine_corrections(p_limit integer default 30) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;begin
if auth.uid() is null or not coalesce(public.has_permission('news.edit'),false) then raise exception 'Permission denied' using errcode='42501';end if;
select coalesce(jsonb_agg(jsonb_build_object('article_id',article_id,'recorded_at',recorded_at,'previous_title',previous_publication->>'title','revised_title',revised_publication->>'title','reason',reason,'status',revised_publication->>'status')),'[]') into result from (select * from fx_news_evidence.article_corrections order by id desc limit greatest(1,least(100,p_limit))) c;
return result;end $fn$;
revoke all on function public.news_engine_corrections(integer) from public,anon;
grant execute on function public.news_engine_corrections(integer) to authenticated;
