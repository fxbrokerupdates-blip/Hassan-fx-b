begin;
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
 'probe_scheduler_enabled',(select probe_runner_enabled from fx_news_evidence.edge_config where singleton),
 'probe_scheduler_daily_claimed',(select case when probe_runner_day=(now() at time zone 'UTC')::date then probe_runner_daily_count else 0 end from fx_news_evidence.edge_config where singleton),
 'probe_scheduler_next_claim',(select probe_runner_next_claim from fx_news_evidence.edge_config where singleton),
 'probe_host_configured',(select probe_host_hash is not null from fx_news_evidence.edge_config where singleton),
 'probe_host_daily_count',(select case when probe_host_day=(now() at time zone 'UTC')::date then probe_host_daily_count else 0 end from fx_news_evidence.edge_config where singleton),
 'auto_approved',(select count(*) from fx_news_evidence.auto_reporting_attempts where state='approved'),
 'auto_review',(select count(*) from fx_news_evidence.auto_reporting_attempts where state='review'),
 'event_candidate_clusters',(select count(*) from fx_news_evidence.direct_event_candidates),
 'aggregator_candidate_clusters',(select count(*) from fx_news_evidence.aggregator_event_candidates),
 'correction_count',(select count(*) from fx_news_evidence.article_corrections),
 'delivery_latency',(select jsonb_build_object('sample_count',count(*),'collection_p50_s',round(percentile_cont(0.5) within group(order by extract(epoch from created_at-original_published_at))::numeric),'processing_p50_s',round(percentile_cont(0.5) within group(order by extract(epoch from published_at-created_at))::numeric),'source_to_publish_p50_s',round(percentile_cont(0.5) within group(order by extract(epoch from published_at-original_published_at))::numeric),'source_to_publish_p95_s',round(percentile_cont(0.95) within group(order by extract(epoch from published_at-original_published_at))::numeric),'newest_source_at',max(original_published_at),'newest_publish_at',max(published_at)) from public.news_articles where status='published' and not is_sample and original_published_at is not null and created_at>=original_published_at and published_at>=created_at and published_at<=now() and published_at>=now()-interval '30 days'),
 'rapid_delivery',(select jsonb_build_object('total',count(*),'visible',count(*) filter(where visible),'fresh_count',count(*) filter(where visible and not is_reobserved),'reobserved_count',count(*) filter(where is_reobserved),'source_to_receipt_p50_s',round((percentile_cont(0.5) within group(order by extract(epoch from received_at-original_published_at)) filter(where visible and not is_reobserved))::numeric,3),'source_to_publish_p50_s',round((percentile_cont(0.5) within group(order by extract(epoch from published_at-original_published_at)) filter(where visible and not is_reobserved))::numeric,3),'source_to_publish_p95_s',round((percentile_cont(0.95) within group(order by extract(epoch from published_at-original_published_at)) filter(where visible and not is_reobserved))::numeric,3),'receipt_to_evidence_p50_s',round((percentile_cont(0.5) within group(order by extract(epoch from evidence_checked_at-received_at)) filter(where visible and not is_reobserved))::numeric,3),'evidence_to_publish_p50_s',round((percentile_cont(0.5) within group(order by extract(epoch from published_at-evidence_checked_at)) filter(where visible and not is_reobserved))::numeric,3)) from public.news_live_headlines),
 'rapid_policies',(select coalesce(jsonb_agg(jsonb_build_object('source',p.organization,'enabled',p.enabled,'status',coalesce(e.last_status,'not activated'),'next_due',e.next_due,'headlines',(select count(*) from public.news_live_headlines l where l.source_id=e.source_id and l.visible),'last_rapid_run',(select jsonb_build_object('received_at',a.received_at,'fetch_completed_at',a.fetch_completed_at,'status',a.status,'eligible',a.eligible_items,'inserted',a.inserted_headlines) from fx_news_evidence.rapid_collection_runs a where a.endpoint=p.endpoint order by a.received_at desc limit 1)) order by p.organization),'[]') from fx_news_evidence.rapid_source_policies p left join fx_news_evidence.edge_sources e using(endpoint)),
 'rapid_fetch_delivery',(select jsonb_build_object('samples',count(*),'fetch_to_publish_p50_s',round(percentile_cont(0.5) within group(order by extract(epoch from published_at-source_fetch_completed_at))::numeric,3),'fetch_to_publish_p95_s',round(percentile_cont(0.95) within group(order by extract(epoch from published_at-source_fetch_completed_at))::numeric,3),'source_to_fetch_p50_s',round(percentile_cont(0.5) within group(order by extract(epoch from source_fetch_completed_at-original_published_at))::numeric,3),'source_to_fetch_p95_s',round(percentile_cont(0.95) within group(order by extract(epoch from source_fetch_completed_at-original_published_at))::numeric,3)) from public.news_live_headlines where visible and not is_reobserved and source_fetch_completed_at is not null),
 'polling_tiers',(select coalesce(jsonb_agg(jsonb_build_object('source',r.organization,'tier',t.tier,'seconds',t.interval_seconds,'next_due',e.next_due,'last_success',e.last_success,'last_status',e.last_status) order by t.interval_seconds),'[]') from fx_news_evidence.polling_tiers t join fx_news_evidence.edge_sources e using(endpoint) join fx_news_evidence.source_reviews r using(source_id) where t.enabled),
 'aggregator_7d_domains',(select count(distinct domain) from fx_news_evidence.aggregator_articles where last_received>now()-interval '7 days')
) into x;
insert into fx_news_evidence.hybrid_metrics(singleton,data) values(true,x) on conflict(singleton) do update set data=excluded.data,updated_at=now();
return x;
end $function$
;
commit;