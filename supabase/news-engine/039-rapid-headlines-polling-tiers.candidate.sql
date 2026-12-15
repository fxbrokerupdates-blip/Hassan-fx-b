begin;
create table fx_news_evidence.polling_tiers(endpoint text primary key, tier text not null check(tier in ('critical','high','medium','low')), interval_seconds integer not null check(interval_seconds between 15 and 86400), permission_evidence text not null, reviewed_at timestamptz not null default now(), enabled boolean not null default true);
alter table fx_news_evidence.polling_tiers enable row level security;
revoke all on fx_news_evidence.polling_tiers from public,anon,authenticated,service_role;
-- The current public RSS documentation authorizes aggregation, not a sub-minute SLA. Conservative five-minute Fed poll; other feeds retain existing cadence unless separately reviewed.
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence) values
('https://www.federalreserve.gov/feeds/press_monetary.xml','medium',300,'https://www.federalreserve.gov/feeds/feeds.htm — official RSS aggregator guidance; conservative interval, robots checks and existing failure backoff retained'),
('https://www.sec.gov/news/pressreleases.rss','low',900,'https://www.sec.gov/about/developer-resources — moderate requests, identifiable bot and fair access; conservative interval; no sub-minute press-release authorization asserted');
create table public.news_live_headlines(id uuid primary key default gen_random_uuid(),source_id uuid not null references public.news_sources(id),slug text not null,title text not null check(length(title) between 3 and 300),source_name text not null,original_url text not null unique,original_published_at timestamptz not null,received_at timestamptz not null,evidence_checked_at timestamptz not null,published_at timestamptz not null,market_impact text not null check(market_impact in ('high','medium','low')),currency text not null,topic text not null,is_reobserved boolean not null,evidence_sha256 text not null check(length(evidence_sha256)=64),visible boolean not null default true,check(original_published_at<=received_at and received_at<=evidence_checked_at and evidence_checked_at<=published_at));
create index news_live_headlines_order on public.news_live_headlines(published_at desc,id);
alter table public.news_live_headlines enable row level security;
revoke all on public.news_live_headlines from public,anon,authenticated,service_role;
grant select(id,slug,title,source_name,original_url,original_published_at,received_at,evidence_checked_at,published_at,market_impact,currency,topic,is_reobserved) on public.news_live_headlines to anon,authenticated;
grant select,insert,update on public.news_live_headlines to service_role;
create policy rapid_read on public.news_live_headlines for select to anon,authenticated using(visible and published_at<=now());
create table fx_news_evidence.live_headline_corrections(original_url text not null,previous_title text not null,observed_title text not null,observed_at timestamptz not null,evidence_sha256 text not null,primary key(original_url,evidence_sha256));
alter table fx_news_evidence.live_headline_corrections enable row level security;
revoke all on fx_news_evidence.live_headline_corrections from public,anon,authenticated;
grant select,insert on fx_news_evidence.live_headline_corrections to service_role;
grant select on fx_news_evidence.polling_tiers to service_role;
create function fx_news_evidence.hide_revoked_headlines() returns trigger language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
 if (tg_table_name='source_reviews' and not (to_jsonb(new)->>'commercial_use_approved')::boolean) or (tg_table_name='edge_sources' and not (to_jsonb(new)->>'approved')::boolean) then update public.news_live_headlines set visible=false where source_id=new.source_id;end if;
 return new;
end $fn$;
revoke all on function fx_news_evidence.hide_revoked_headlines() from public,anon,authenticated;
create trigger rapid_rights_revoked after update of commercial_use_approved on fx_news_evidence.source_reviews for each row execute function fx_news_evidence.hide_revoked_headlines();
create trigger rapid_endpoint_revoked after update of approved on fx_news_evidence.edge_sources for each row execute function fx_news_evidence.hide_revoked_headlines();
CREATE OR REPLACE FUNCTION public.news_engine_edge_finish(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e fx_news_evidence.edge_sources%rowtype; s public.news_sources%rowtype; item record; ts timestamptz; ttl text; url text; h text; n int; valid int:=0; added int:=0; dup int:=0; failure text; category text; pol fx_news_evidence.feed_policies%rowtype; received_at timestamptz:=clock_timestamp(); cadence int:=3600; fast_count int:=0; old_article boolean;
begin
select * into e from fx_news_evidence.edge_sources where source_id=p_source and lease=p_lease and lease_until>=now() for update;
if not found then raise exception 'Invalid or expired collector lease';end if;
select coalesce((select interval_seconds from fx_news_evidence.polling_tiers where endpoint=e.endpoint and enabled),3600) into cadence;
select * into strict s from public.news_sources where id=p_source;
if not e.approved or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) or not exists(select 1 from fx_news_evidence.source_reviews where source_id=p_source and commercial_use_approved) then raise exception 'Source disabled';end if;
select * into pol from fx_news_evidence.feed_policies where endpoint=e.endpoint and active;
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
 old_article:=exists(select 1 from public.news_articles where original_url=url);
 if e.endpoint='https://www.federalreserve.gov/feeds/press_monetary.xml' and url~'^https://www\\.federalreserve\\.gov/newsevents/pressreleases/monetary[0-9]{8}[a-z]?\\.htm$' and ts<=received_at and ttl~*'^(Federal Reserve (issues|releases|publishes|announces) (FOMC|minutes|statement|monetary policy|discount rate|summary of economic projections|implementation note|economic projections|tentative))' and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization='Federal Reserve' and sr.commercial_use_approved and sr.rights_url='https://www.federalreserve.gov/disclaimer.htm') then
  if exists(select 1 from public.news_live_headlines where original_url=url and title is distinct from ttl) then
   insert into fx_news_evidence.live_headline_corrections(original_url,previous_title,observed_title,observed_at,evidence_sha256) select url,title,ttl,clock_timestamp(),encode(sha256(convert_to(p_xml,'UTF8')),'hex') from public.news_live_headlines where original_url=url and visible on conflict do nothing;
   update public.news_live_headlines set visible=false where original_url=url and visible;
  else
   insert into public.news_live_headlines(source_id,slug,title,source_name,original_url,original_published_at,received_at,evidence_checked_at,published_at,market_impact,currency,topic,is_reobserved,evidence_sha256)
   values(p_source,'official-'||left(h,32),ttl,'Federal Reserve — Monetary policy',url,ts,received_at,clock_timestamp(),clock_timestamp(),case when ttl~*'FOMC statement|monetary policy decision|implementation note' then 'high' else 'medium' end,'USD','central_banks',old_article or ts<received_at-interval '1 day',encode(sha256(convert_to(p_xml,'UTF8')),'hex')) on conflict(original_url) do nothing;
   get diagnostics n=row_count;fast_count:=fast_count+n;
  end if;
 end if;
 insert into public.news_articles(news_type,slug,title,content_origin,source_id,source_name,original_url,original_published_at,country,market,status,needs_review_reason,noindex,dedupe_hash,title_fingerprint,show_on_home)
 select 'trading','official-'||left(h,32),ttl,'source_excerpt',s.id,s.name,url,ts,s.country,category,'pending_review','Verify item-level rights, facts, attribution and original reporting',true,h,md5(lower(regexp_replace(ttl,'[^[:alnum:]]','','g'))),false where not exists(select 1 from public.news_articles where original_url=url) on conflict do nothing;
 get diagnostics n=row_count;added:=added+n;dup:=dup+1-n;
 end loop;
 if valid=0 then raise exception 'No current valid feed items';end if;
 exception when others then failure:=left(sqlerrm,120);valid:=0;added:=0;dup:=0;end;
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
return jsonb_build_object('status',coalesce(failure,'success'),'valid',valid,'inserted',added,'duplicates',dup,'live_headlines_added',fast_count);
end $function$
;
-- Re-evaluate only successful sources, never accelerate failed/restricted retries.
update fx_news_evidence.edge_sources e set next_due=least(e.next_due,e.last_success+make_interval(secs=>t.interval_seconds)) from fx_news_evidence.polling_tiers t where t.endpoint=e.endpoint and t.enabled and e.approved and e.last_status='success' and e.failures=0 and (e.lease_until is null or e.lease_until<now());
do $job$ declare j bigint;begin select jobid into j from cron.job where jobname='fx-news-safe-collector-candidate' and command='select fx_news_evidence.invoke_edge_collector()' and active;if j is not null then perform cron.alter_job(j,schedule=>'* * * * *');end if;end $job$;
commit;