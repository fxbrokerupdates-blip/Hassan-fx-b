begin;
alter table public.news_live_headlines add column source_fetch_completed_at timestamptz check(source_fetch_completed_at is null or (source_fetch_completed_at>=original_published_at and source_fetch_completed_at<=received_at));
grant select(source_fetch_completed_at) on public.news_live_headlines to anon,authenticated;
create table fx_news_evidence.rapid_collection_runs(id bigint generated always as identity primary key,source_id uuid not null references public.news_sources(id),endpoint text not null,received_at timestamptz not null,fetch_completed_at timestamptz,status text not null,valid_items int not null,eligible_items int not null,inserted_headlines int not null,sample_title text,sample_url text);
alter table fx_news_evidence.rapid_collection_runs enable row level security;
revoke all on fx_news_evidence.rapid_collection_runs from public,anon,authenticated;
grant insert on fx_news_evidence.rapid_collection_runs to service_role;
grant usage on sequence fx_news_evidence.rapid_collection_runs_id_seq to service_role;
create index rapid_collection_runs_endpoint_time on fx_news_evidence.rapid_collection_runs(endpoint,received_at desc);
CREATE OR REPLACE FUNCTION public.news_engine_edge_finish_v2(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text, p_fetch_completed_at timestamptz)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e fx_news_evidence.edge_sources%rowtype; s public.news_sources%rowtype; item record; ts timestamptz; ttl text; url text; h text; n int; valid int:=0; added int:=0; dup int:=0; failure text; category text; pol fx_news_evidence.feed_policies%rowtype; received_at timestamptz:=clock_timestamp(); cadence int:=3600; fast_count int:=0; old_article boolean; rp fx_news_evidence.rapid_source_policies%rowtype; eligible int:=0; collected_at timestamptz; sample_title text; sample_url text;
begin
select * into e from fx_news_evidence.edge_sources where source_id=p_source and lease=p_lease and lease_until>=now() for update;
if not found then raise exception 'Invalid or expired collector lease';end if;
if p_status='ok' and p_http=200 and p_fetch_completed_at between received_at-interval '60 seconds' and received_at then collected_at:=p_fetch_completed_at;end if;
select coalesce((select interval_seconds from fx_news_evidence.polling_tiers where endpoint=e.endpoint and enabled),3600) into cadence;
select * into strict s from public.news_sources where id=p_source;
if not e.approved or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) or not exists(select 1 from fx_news_evidence.source_reviews where source_id=p_source and commercial_use_approved) then raise exception 'Source disabled';end if;
select * into pol from fx_news_evidence.feed_policies where endpoint=e.endpoint and active;
select * into rp from fx_news_evidence.rapid_source_policies where endpoint=e.endpoint and enabled;
if p_status<>'ok' or p_http is distinct from 200 then failure:=left(coalesce(p_status,'failed'),80);else
 begin
 if p_xml is null or octet_length(p_xml)>2000000 or p_xml~* '<!\s*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then raise exception 'Invalid feed XML';end if;
 category:=case when s.source_type='central_bank' then 'central_banks' when s.source_type='regulator' then 'stock_markets' else 'economic_data' end;
 for item in
 select * from xmltable('/*[local-name()="rss"]/*[local-name()="channel"]/*[local-name()="item"]' passing xmlparse(document p_xml) columns title text path '*[local-name()="title"]',link text path '*[local-name()="link"]',published text path '*[local-name()="pubDate"]')
 union all
 select * from xmltable('/*[local-name()="feed"]/*[local-name()="entry"]' passing xmlparse(document p_xml) columns title text path '*[local-name()="title"]',link text path '*[local-name()="link"][@rel="alternate" or not(@rel)]/@href',published text path '*[local-name()="published"]')
 union all
 select * from xmltable(XMLNAMESPACES('http://www.w3.org/1999/02/22-rdf-syntax-ns#' AS rdf,'http://purl.org/rss/1.0/' AS rss,'http://purl.org/dc/elements/1.1/' AS dc), '/rdf:RDF/rss:item' passing xmlparse(document p_xml) columns title text path 'rss:title',link text path 'rss:link',published text path 'dc:date')
 where e.host in ('www.rba.gov.au','www.bankofcanada.ca')
 limit 100
 loop
 ttl:=btrim(regexp_replace(coalesce(item.title,''),'[[:space:]]+',' ','g'));url:=split_part(btrim(coalesce(item.link,'')),'#',1);
 if length(ttl) not between 3 and 300 or length(url)>2048 or item.published is null or item.published!~* '(GMT|UTC|EST|EDT|Z|[+-][0-9]{2}:?[0-9]{2})$' then continue;end if;
 if e.endpoint='https://www.eia.gov/rss/press_rss.xml' and url~'^/pressroom/releases/press[0-9]+[.]php$' then url:='https://www.eia.gov'||url;end if;
 if pol.endpoint is not null then
 if pol.upgrade_http and url like 'http://'||e.host||'/%' then url:='https://' || substr(url,8);end if;
 if url!~pol.article_pattern or (pol.title_pattern is not null and ttl!~*pol.title_pattern) then continue;end if;
 else
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or (e.host='www.rba.gov.au' and url!~'^https://www\.rba\.gov\.au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}\.html$') or (e.host='www.bankofcanada.ca' and url!~'^https://www\.bankofcanada\.ca/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$') or (e.host='www.cftc.gov' and url!~'^https://www\.cftc\.gov/PressRoom/PressReleases/[0-9]+-[0-9]+$') or (e.host='www.sec.gov' and url!~'^https://www\.sec\.gov/(newsroom/press-releases|news/press-release)/[a-z0-9-]+$') or (e.host='www.census.gov' and url!~'^https://www\.census\.gov/(economic-indicators|newsroom|foreign-trade|construction|retail|manufacturing|mtis|wholesale|housing)/[A-Za-z0-9_./-]+$') or e.host not in ('www.gov.uk','www.federalreserve.gov','www.rba.gov.au','www.bankofcanada.ca','www.cftc.gov','www.sec.gov','www.census.gov') then continue;end if;
 end if;
 begin ts:=item.published::timestamptz;exception when others then continue;end;
 if ts<now()-interval '30 days' or ts>now()+interval '5 minutes' then continue;end if;
 valid:=valid+1;h:=encode(sha256(convert_to(url,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(url,0));
 if rp.endpoint is not null and url~rp.article_pattern and sample_title is null then sample_title:=ttl;sample_url:=url;end if;
 old_article:=exists(select 1 from public.news_articles where original_url=url);
 if rp.endpoint is not null and url~rp.article_pattern and ts<=received_at and ttl~*rp.title_pattern and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization=rp.organization and sr.commercial_use_approved and sr.rights_url=rp.rights_url) then
  eligible:=eligible+1;
  if exists(select 1 from public.news_live_headlines where original_url=url and title is distinct from ttl) then
   insert into fx_news_evidence.live_headline_corrections(original_url,previous_title,observed_title,observed_at,evidence_sha256) select url,title,ttl,clock_timestamp(),encode(sha256(convert_to(p_xml,'UTF8')),'hex') from public.news_live_headlines where original_url=url and visible on conflict do nothing;
   update public.news_live_headlines set visible=false where original_url=url and visible;
  else
   insert into public.news_live_headlines(source_id,slug,title,source_name,original_url,original_published_at,received_at,evidence_checked_at,published_at,market_impact,currency,topic,is_reobserved,evidence_sha256,source_fetch_completed_at)
   values(p_source,'official-'||left(h,32),ttl,rp.attribution||case when rp.currency='AUD' then ' '||extract(year from ts)::int::text else '' end,url,ts,received_at,clock_timestamp(),clock_timestamp(),case when ttl~*rp.high_pattern then 'high' else 'medium' end,rp.currency,rp.topic,old_article or e.last_success is null or ts<=greatest(e.last_success,rp.reviewed_at),encode(sha256(convert_to(p_xml,'UTF8')),'hex'),case when collected_at>=ts then collected_at end) on conflict(original_url) do nothing;
   get diagnostics n=row_count;fast_count:=fast_count+n;
  end if;
 end if;
 insert into public.news_articles(news_type,slug,title,content_origin,source_id,source_name,original_url,original_published_at,country,market,status,needs_review_reason,noindex,dedupe_hash,title_fingerprint,show_on_home)
 select 'trading','official-'||left(h,32),ttl,'source_excerpt',s.id,s.name,url,ts,s.country,category,'pending_review','Verify item-level rights, facts, attribution and original reporting',true,h,md5(lower(regexp_replace(ttl,'[^[:alnum:]]','','g'))),false where not exists(select 1 from public.news_articles where original_url=url) on conflict do nothing;
 get diagnostics n=row_count;added:=added+n;dup:=dup+1-n;
 end loop;
 if valid=0 then raise exception 'No current valid feed items';end if;
 exception when others then failure:=left(sqlerrm,120);valid:=0;added:=0;dup:=0;fast_count:=0;eligible:=0;end;
end if;
if failure is null then
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=0,last_status='success',last_checked=now(),last_success=now(),valid_items=valid,next_due=clock_timestamp()+make_interval(secs=>cadence) where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status='verified',connection_checked_at=now(),valid_items=valid,http_status=p_http,response_bytes=octet_length(p_xml) where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_success_at=now(),last_error=null,consecutive_failures=0,articles_collected=articles_collected+added where id=p_source;
else
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=failures+1,last_status=failure,last_checked=now(),valid_items=0,next_due=now()+make_interval(mins=>least(1440,60*power(2,least(5,failures+1))::int)) where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status=case when p_status='robots_restricted' or p_http in(401,403,429) then 'restricted' else 'unavailable' end,connection_checked_at=now(),valid_items=0,http_status=p_http where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_failure_at=now(),last_error=failure,consecutive_failures=consecutive_failures+1,error_count=error_count+1 where id=p_source;
end if;
insert into public.news_source_runs(source_id,trigger,finished_at,status,fetched,inserted,duplicates,queued_for_review,error) values(p_source,'schedule',now(),case when failure is null then 'success' else 'failed' end,valid,added,dup,added,failure);
if rp.endpoint is not null then
 insert into fx_news_evidence.rapid_collection_runs(source_id,endpoint,received_at,fetch_completed_at,status,valid_items,eligible_items,inserted_headlines,sample_title,sample_url) values(p_source,e.endpoint,received_at,collected_at,coalesce(failure,'success'),valid,eligible,fast_count,sample_title,sample_url);
 end if;
return jsonb_build_object('status',coalesce(failure,'success'),'valid',valid,'inserted',added,'duplicates',dup,'live_headlines_added',fast_count);
end $function$
;
revoke all on function public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz) from public,anon,authenticated;
grant execute on function public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz) to service_role;
create or replace function public.news_engine_edge_finish(p_source uuid,p_lease uuid,p_status text,p_http integer,p_xml text) returns jsonb language sql set search_path=pg_catalog as $fn$ select public.news_engine_edge_finish_v2(p_source,p_lease,p_status,p_http,p_xml,null::timestamptz) $fn$;
revoke all on function public.news_engine_edge_finish(uuid,uuid,text,integer,text) from public,anon,authenticated;
grant execute on function public.news_engine_edge_finish(uuid,uuid,text,integer,text) to service_role;
-- The exact fixed announcement URL is authoritative; permit generic first-party rate-decision titles too.
update fx_news_evidence.rapid_source_policies set title_pattern='^(Bank of Canada |Interest rate|Policy interest rate|Target for the overnight rate)' where organization='Bank of Canada';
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