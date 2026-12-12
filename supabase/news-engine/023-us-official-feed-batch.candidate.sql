CREATE OR REPLACE FUNCTION public.news_engine_edge_finish(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e fx_news_evidence.edge_sources%rowtype; s public.news_sources%rowtype; item record; ts timestamptz; ttl text; url text; h text; n int; valid int:=0; added int:=0; dup int:=0; failure text; category text;
begin
select * into e from fx_news_evidence.edge_sources where source_id=p_source and lease=p_lease and lease_until>=now() for update;
if not found then raise exception 'Invalid or expired collector lease';end if;
select * into strict s from public.news_sources where id=p_source;
if not e.approved or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) or not exists(select 1 from fx_news_evidence.source_reviews where source_id=p_source and commercial_use_approved) then raise exception 'Source disabled';end if;
if p_status<>'ok' or p_http is distinct from 200 then failure:=left(coalesce(p_status,'failed'),80);else
 begin
 if p_xml is null or octet_length(p_xml)>2000000 or p_xml~* '<!\s*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then raise exception 'Invalid feed XML';end if;
 category:=case when s.source_type='central_bank' then 'central_banks' when s.source_type='regulator' then 'regulation' else 'economic_data' end;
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
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or (e.host='www.rba.gov.au' and url!~'^https://www\.rba\.gov\.au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}\.html$') or (e.host='www.bankofcanada.ca' and url!~'^https://www\.bankofcanada\.ca/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$') or (e.host='www.cftc.gov' and url!~'^https://www\.cftc\.gov/PressRoom/PressReleases/[0-9]+-[0-9]+$') or (e.host='www.sec.gov' and url!~'^https://www\.sec\.gov/(newsroom/press-releases|news/press-release)/[a-z0-9-]+$') or (e.host='www.census.gov' and url!~'^https://www\.census\.gov/(economic-indicators|newsroom|foreign-trade|construction|retail|manufacturing|mtis|wholesale|housing)/[A-Za-z0-9_./-]+$') or e.host not in ('www.gov.uk','www.federalreserve.gov','www.rba.gov.au','www.bankofcanada.ca','www.cftc.gov','www.sec.gov','www.census.gov') then continue;end if;
 begin ts:=item.published::timestamptz;exception when others then continue;end;
 if ts<now()-interval '30 days' or ts>now()+interval '5 minutes' then continue;end if;
 valid:=valid+1;h:=encode(sha256(convert_to(url,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(url,0));
 insert into public.news_articles(news_type,slug,title,content_origin,source_id,source_name,original_url,original_published_at,country,market,status,needs_review_reason,noindex,dedupe_hash,title_fingerprint,show_on_home)
 select 'trading','official-'||left(h,32),ttl,'source_excerpt',s.id,s.name,url,ts,s.country,category,'pending_review','Verify item-level rights, facts, attribution and original reporting',true,h,md5(lower(regexp_replace(ttl,'[^[:alnum:]]','','g'))),false where not exists(select 1 from public.news_articles where original_url=url) on conflict do nothing;
 get diagnostics n=row_count;added:=added+n;dup:=dup+1-n;
 end loop;
 if valid=0 then raise exception 'No current valid feed items';end if;
 exception when others then failure:=left(sqlerrm,120);valid:=0;added:=0;dup:=0;end;
end if;
if failure is null then
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=0,last_status='success',last_checked=now(),last_success=now(),valid_items=valid,next_due=now()+interval '1 hour' where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status='verified',connection_checked_at=now(),valid_items=valid,http_status=p_http,response_bytes=octet_length(p_xml) where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_success_at=now(),last_error=null,consecutive_failures=0,articles_collected=articles_collected+added where id=p_source;
else
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=failures+1,last_status=failure,last_checked=now(),valid_items=0,next_due=now()+make_interval(mins=>least(1440,60*power(2,least(5,failures+1))::int)) where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status=case when p_status='robots_restricted' or p_http in(401,403,429) then 'restricted' else 'unavailable' end,connection_checked_at=now(),valid_items=0,http_status=p_http where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_failure_at=now(),last_error=failure,consecutive_failures=consecutive_failures+1,error_count=error_count+1 where id=p_source;
end if;
insert into public.news_source_runs(source_id,trigger,finished_at,status,fetched,inserted,duplicates,queued_for_review,error) values(p_source,'schedule',now(),case when failure is null then 'success' else 'failed' end,valid,added,dup,added,failure);
return jsonb_build_object('status',coalesce(failure,'success'),'valid',valid,'inserted',added,'duplicates',dup);
end $function$
;
with seeds(name,site,feed,host,kind,organization,directory,rights,notes) as (values
('CFTC — Press releases','https://www.cftc.gov/','https://www.cftc.gov/RSS/RSSGP/rssgp.xml','www.cftc.gov','regulator','Commodity Futures Trading Commission','https://www.cftc.gov/RSS/index.htm','https://www.cftc.gov/WebPolicy/index.htm','Government-created material only; acknowledge CFTC; exclude third-party material, marks and images; individual review required.'),
('SEC — Press releases','https://www.sec.gov/','https://www.sec.gov/news/pressreleases.rss','www.sec.gov','regulator','Securities and Exchange Commission','https://www.sec.gov/newsroom/press-releases','https://www.sec.gov/about/webmaster-frequently-asked-questions','Federal government-created material only; attribute SEC; exclude third-party material, marks and images; individual review required.'),
('US Census Bureau — Economic indicators','https://www.census.gov/','https://www.census.gov/economic-indicators/indicator.xml','www.census.gov','institution','US Census Bureau','https://www.census.gov/about/contact-us/feeds.html','https://www.census.gov/about/policies/citation.html','Public-use government facts with Census citation; exclude third-party material, logos and images; individual review required.')
), inserted as (insert into public.news_sources(name,website_url,feed_url,source_type,news_type,country,refresh_minutes,enabled,trusted,auto_publish,collection_permitted) select name,site,feed,kind,'trading','US',60,false,false,false,false from seeds z where not exists(select 1 from public.news_sources n where n.feed_url=z.feed) returning id)
select count(*) from inserted;
with seeds(feed,host,organization,directory,rights,notes) as (values
('https://www.cftc.gov/RSS/RSSGP/rssgp.xml','www.cftc.gov','Commodity Futures Trading Commission','https://www.cftc.gov/RSS/index.htm','https://www.cftc.gov/WebPolicy/index.htm','Government-created material only; acknowledge CFTC; exclude third-party material and marks; individual review required.'),
('https://www.sec.gov/news/pressreleases.rss','www.sec.gov','Securities and Exchange Commission','https://www.sec.gov/newsroom/press-releases','https://www.sec.gov/about/webmaster-frequently-asked-questions','Government-created material only; attribute SEC; exclude third-party material and marks; individual review required.'),
('https://www.census.gov/economic-indicators/indicator.xml','www.census.gov','US Census Bureau','https://www.census.gov/about/contact-us/feeds.html','https://www.census.gov/about/policies/citation.html','Public-use government facts with Census citation; exclude third-party material and marks; individual review required.')
) insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes,commercial_use_approved) select n.id,z.organization,z.directory,z.rights,z.notes,true from seeds z join public.news_sources n on n.feed_url=z.feed on conflict(source_id) do update set rights_url=excluded.rights_url,rights_notes=excluded.rights_notes,commercial_use_approved=true where source_reviews.verification_status='discovered' and source_reviews.rights_url is null and not source_reviews.commercial_use_approved;
insert into fx_news_evidence.edge_sources(source_id,endpoint,host,approved) select n.id,n.feed_url,split_part(n.feed_url,'/',3),true from public.news_sources n join fx_news_evidence.source_reviews v on v.source_id=n.id where n.feed_url in ('https://www.cftc.gov/RSS/RSSGP/rssgp.xml','https://www.sec.gov/news/pressreleases.rss','https://www.census.gov/economic-indicators/indicator.xml') and v.commercial_use_approved and v.verification_status='discovered' on conflict do nothing;