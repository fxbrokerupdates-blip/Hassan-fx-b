begin;
CREATE OR REPLACE FUNCTION public.news_engine_edge_finish_v2(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text, p_fetch_completed_at timestamp with time zone)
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
 select * from xmltable('/*[local-name()="rss"]/*[local-name()="channel"]/*[local-name()="item"]' passing xmlparse(document p_xml) columns title text path '*[local-name()="title"]',link text path '*[local-name()="link"]',published text path '*[local-name()="pubDate"]', creator text path '*[local-name()="creator" and namespace-uri()="http://purl.org/dc/elements/1.1/"]')
 union all
 select * from xmltable('/*[local-name()="feed"]/*[local-name()="entry"]' passing xmlparse(document p_xml) columns title text path '*[local-name()="title"]',link text path '*[local-name()="link"][@rel="alternate" or not(@rel)]/@href',published text path '*[local-name()="published"]', creator text path '*[local-name()="creator" and namespace-uri()="http://purl.org/dc/elements/1.1/"]')
 union all
 select * from xmltable(XMLNAMESPACES('http://www.w3.org/1999/02/22-rdf-syntax-ns#' AS rdf,'http://purl.org/rss/1.0/' AS rss,'http://purl.org/dc/elements/1.1/' AS dc), '/rdf:RDF/rss:item' passing xmlparse(document p_xml) columns title text path 'rss:title',link text path 'rss:link',published text path 'dc:date', creator text path '*[local-name()="creator" and namespace-uri()="http://purl.org/dc/elements/1.1/"]')
 where e.host in ('www.rba.gov.au','www.bankofcanada.ca')
 limit 100
 loop
 ttl:=btrim(regexp_replace(coalesce(item.title,''),'[[:space:]]+',' ','g'));url:=split_part(btrim(coalesce(item.link,'')),'#',1);
 if length(ttl) not between 3 and 300 or length(url)>2048 or item.published is null or item.published!~* '(GMT|UTC|EST|EDT|Z|[+-][0-9]{2}:?[0-9]{2})$' then continue;end if;
 if e.endpoint='https://www.eia.gov/rss/press_rss.xml' and url~'^/pressroom/releases/press[0-9]+[.]php$' then url:='https://www.eia.gov'||url;end if;
 -- C&SD publishes root-relative links in its official statistical-release RSS.
 if e.endpoint='https://www.censtatd.gov.hk/data/en/press_release/rss.xml' and url~'^/en/press_release_detail[.]html[?]id=[0-9]+(&r=rss)? and url like 'http://'||e.host||'/%' then url:='https://' || substr(url,8);end if;
 if url!~pol.article_pattern or (pol.title_pattern is not null and ttl!~*pol.title_pattern) then continue;end if;
 else
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or (e.host='www.rba.gov.au' and url!~'^https://www\.rba\.gov\.au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}\.html$') or (e.host='www.bankofcanada.ca' and url!~'^https://www\.bankofcanada\.ca/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$') or (e.host='www.cftc.gov' and url!~'^https://www\.cftc\.gov/PressRoom/PressReleases/[0-9]+-[0-9]+$') or (e.host='www.sec.gov' and url!~'^https://www\.sec\.gov/(newsroom/press-releases|news/press-release)/[a-z0-9-]+$') or (e.host='www.census.gov' and url!~'^https://www\.census\.gov/(economic-indicators|newsroom|foreign-trade|construction|retail|manufacturing|mtis|wholesale|housing)/[A-Za-z0-9_./-]+$') or e.host not in ('www.gov.uk','www.federalreserve.gov','www.rba.gov.au','www.bankofcanada.ca','www.cftc.gov','www.sec.gov','www.census.gov') then continue;end if;
 end if;
 begin ts:=item.published::timestamptz;exception when others then continue;end;
 if ts<now()-interval '30 days' or ts>now()+interval '5 minutes' then continue;end if;
 -- Federal Register: strict independent issuer and prior-day publication date.
 if e.host='www.federalregister.gov' then
  if pol.endpoint is null or item.creator is null or item.creator is distinct from (case e.endpoint
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=international-trade-administration' then 'Commerce Department, International Trade Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=industry-and-security-bureau' then 'Commerce Department, Industry and Security Bureau'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=international-trade-commission' then 'International Trade Commission'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-crimes-enforcement-network' then 'Treasury Department, Financial Crimes Enforcement Network'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-deposit-insurance-corporation' then 'Federal Deposit Insurance Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-housing-finance-agency' then 'Federal Housing Finance Agency'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=national-credit-union-administration' then 'National Credit Union Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=internal-revenue-service' then 'Treasury Department, Internal Revenue Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-assets-control-office' then 'Treasury Department, Foreign Assets Control Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-energy-regulatory-commission' then 'Energy Department, Federal Energy Regulatory Commission'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=agricultural-marketing-service' then 'Agriculture Department, Agricultural Marketing Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=farm-credit-administration' then 'Farm Credit Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=export-import-bank' then 'Export-Import Bank'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=small-business-administration' then 'Small Business Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=trade-representative-office-of-united-states' then 'Trade Representative, Office of United States'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=economic-development-administration' then 'Commerce Department, Economic Development Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=pension-benefit-guaranty-corporation' then 'Pension Benefit Guaranty Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=employee-benefits-security-administration' then 'Labor Department, Employee Benefits Security Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=bureau-of-the-fiscal-service' then 'Treasury Department, Bureau of the Fiscal Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=commodity-credit-corporation' then 'Agriculture Department, Commodity Credit Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=community-development-financial-institutions-fund' then 'Treasury Department, Community Development Financial Institutions Fund'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=economic-research-service' then 'Agriculture Department, Economic Research Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-research-office' then 'Treasury Department, Financial Research Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-stability-oversight-council' then 'Financial Stability Oversight Council'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-agricultural-service' then 'Agriculture Department, Foreign Agricultural Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-trade-zones-board' then 'Commerce Department, Foreign-Trade Zones Board'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=investment-security-office' then 'Treasury Department, Investment Security Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=management-and-budget-office' then 'Management and Budget Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=ocean-energy-management-bureau' then 'Interior Department, Ocean Energy Management Bureau'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-customs-and-border-protection' then 'Homeland Security Department, U.S. Customs and Border Protection'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-international-development-finance-corporation' then 'U.S. International Development Finance Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=trade-and-development-agency' then 'Trade and Development Agency'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-financial-institutions-examination-council' then 'Federal Financial Institutions Examination Council'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=employment-and-training-administration' then 'Labor Department, Employment and Training Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=energy-department' then 'Energy Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=treasury-department' then 'Treasury Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=agriculture-department' then 'Agriculture Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-china-economic-and-security-review-commission' then 'U.S.-China Economic and Security Review Commission'
    else null end) then continue;end if;
  if ts>now() or (ts at time zone 'America/New_York')::date >= (now() at time zone 'America/New_York')::date or split_part(url,'/',5)||'/'||split_part(url,'/',6)||'/'||split_part(url,'/',7)<>to_char(ts at time zone 'America/New_York','YYYY/MM/DD') then continue;end if;
 end if;
 valid:=valid+1;h:=encode(sha256(convert_to(url,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(url,0));
 if rp.endpoint is not null and url~rp.article_pattern and sample_title is null then sample_title:=ttl;sample_url:=url;end if;
 old_article:=exists(select 1 from public.news_articles where original_url=url);
 if e.host not in ('www.federalregister.gov','www.censtatd.gov.hk','www.treasury.govt.nz') and rp.endpoint is not null and url~rp.article_pattern and ts<=received_at and ttl~*rp.title_pattern and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization=rp.organization and sr.commercial_use_approved and sr.rights_url=rp.rights_url) then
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
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=failures+1,last_status=failure,last_checked=now(),valid_items=0,next_due=case when p_status='robots_restricted' or p_http in(401,403) then now()+interval '7 days' when p_http=406 then now()+interval '1 day' else now()+make_interval(mins=>least(1440,60*power(2,least(5,failures+1))::int)) end where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status=case when p_status='robots_restricted' or p_http in(401,403,429) then 'restricted' else 'unavailable' end,connection_checked_at=now(),valid_items=0,http_status=p_http where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_failure_at=now(),last_error=failure,consecutive_failures=consecutive_failures+1,error_count=error_count+1 where id=p_source;
end if;
insert into public.news_source_runs(source_id,trigger,finished_at,status,fetched,inserted,duplicates,queued_for_review,error) values(p_source,'schedule',now(),case when failure is null then 'success' else 'failed' end,valid,added,dup,added,failure);
if rp.endpoint is not null then
 insert into fx_news_evidence.rapid_collection_runs(source_id,endpoint,received_at,fetch_completed_at,status,valid_items,eligible_items,inserted_headlines,sample_title,sample_url) values(p_source,e.endpoint,received_at,collected_at,coalesce(failure,'success'),valid,eligible,fast_count,sample_title,sample_url);
 end if;
return jsonb_build_object('status',coalesce(failure,'success'),'valid',valid,'inserted',added,'duplicates',dup,'live_headlines_added',fast_count);
end $function$
 then url:='https://www.censtatd.gov.hk'||split_part(url,'&r=rss',1);end if;
 if pol.endpoint is not null then
 if pol.upgrade_http and url like 'http://'||e.host||'/%' then url:='https://' || substr(url,8);end if;
 if url!~pol.article_pattern or (pol.title_pattern is not null and ttl!~*pol.title_pattern) then continue;end if;
 else
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or (e.host='www.rba.gov.au' and url!~'^https://www\.rba\.gov\.au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}\.html$') or (e.host='www.bankofcanada.ca' and url!~'^https://www\.bankofcanada\.ca/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$') or (e.host='www.cftc.gov' and url!~'^https://www\.cftc\.gov/PressRoom/PressReleases/[0-9]+-[0-9]+$') or (e.host='www.sec.gov' and url!~'^https://www\.sec\.gov/(newsroom/press-releases|news/press-release)/[a-z0-9-]+$') or (e.host='www.census.gov' and url!~'^https://www\.census\.gov/(economic-indicators|newsroom|foreign-trade|construction|retail|manufacturing|mtis|wholesale|housing)/[A-Za-z0-9_./-]+$') or e.host not in ('www.gov.uk','www.federalreserve.gov','www.rba.gov.au','www.bankofcanada.ca','www.cftc.gov','www.sec.gov','www.census.gov') then continue;end if;
 end if;
 begin ts:=item.published::timestamptz;exception when others then continue;end;
 if ts<now()-interval '30 days' or ts>now()+interval '5 minutes' then continue;end if;
 -- Federal Register: strict independent issuer and prior-day publication date.
 if e.host='www.federalregister.gov' then
  if pol.endpoint is null or item.creator is null or item.creator is distinct from (case e.endpoint
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=international-trade-administration' then 'Commerce Department, International Trade Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=industry-and-security-bureau' then 'Commerce Department, Industry and Security Bureau'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=international-trade-commission' then 'International Trade Commission'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-crimes-enforcement-network' then 'Treasury Department, Financial Crimes Enforcement Network'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-deposit-insurance-corporation' then 'Federal Deposit Insurance Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-housing-finance-agency' then 'Federal Housing Finance Agency'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=national-credit-union-administration' then 'National Credit Union Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=internal-revenue-service' then 'Treasury Department, Internal Revenue Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-assets-control-office' then 'Treasury Department, Foreign Assets Control Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-energy-regulatory-commission' then 'Energy Department, Federal Energy Regulatory Commission'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=agricultural-marketing-service' then 'Agriculture Department, Agricultural Marketing Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=farm-credit-administration' then 'Farm Credit Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=export-import-bank' then 'Export-Import Bank'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=small-business-administration' then 'Small Business Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=trade-representative-office-of-united-states' then 'Trade Representative, Office of United States'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=economic-development-administration' then 'Commerce Department, Economic Development Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=pension-benefit-guaranty-corporation' then 'Pension Benefit Guaranty Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=employee-benefits-security-administration' then 'Labor Department, Employee Benefits Security Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=bureau-of-the-fiscal-service' then 'Treasury Department, Bureau of the Fiscal Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=commodity-credit-corporation' then 'Agriculture Department, Commodity Credit Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=community-development-financial-institutions-fund' then 'Treasury Department, Community Development Financial Institutions Fund'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=economic-research-service' then 'Agriculture Department, Economic Research Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-research-office' then 'Treasury Department, Financial Research Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=financial-stability-oversight-council' then 'Financial Stability Oversight Council'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-agricultural-service' then 'Agriculture Department, Foreign Agricultural Service'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=foreign-trade-zones-board' then 'Commerce Department, Foreign-Trade Zones Board'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=investment-security-office' then 'Treasury Department, Investment Security Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=management-and-budget-office' then 'Management and Budget Office'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=ocean-energy-management-bureau' then 'Interior Department, Ocean Energy Management Bureau'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-customs-and-border-protection' then 'Homeland Security Department, U.S. Customs and Border Protection'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-international-development-finance-corporation' then 'U.S. International Development Finance Corporation'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=trade-and-development-agency' then 'Trade and Development Agency'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=federal-financial-institutions-examination-council' then 'Federal Financial Institutions Examination Council'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=employment-and-training-administration' then 'Labor Department, Employment and Training Administration'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=energy-department' then 'Energy Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=treasury-department' then 'Treasury Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=agriculture-department' then 'Agriculture Department'
    when 'https://www.federalregister.gov/api/v1/documents.rss?conditions%5Bagencies%5D%5B%5D=u-s-china-economic-and-security-review-commission' then 'U.S.-China Economic and Security Review Commission'
    else null end) then continue;end if;
  if ts>now() or (ts at time zone 'America/New_York')::date >= (now() at time zone 'America/New_York')::date or split_part(url,'/',5)||'/'||split_part(url,'/',6)||'/'||split_part(url,'/',7)<>to_char(ts at time zone 'America/New_York','YYYY/MM/DD') then continue;end if;
 end if;
 valid:=valid+1;h:=encode(sha256(convert_to(url,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(url,0));
 if rp.endpoint is not null and url~rp.article_pattern and sample_title is null then sample_title:=ttl;sample_url:=url;end if;
 old_article:=exists(select 1 from public.news_articles where original_url=url);
 if e.host<>'www.federalregister.gov' and rp.endpoint is not null and url~rp.article_pattern and ts<=received_at and ttl~*rp.title_pattern and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization=rp.organization and sr.commercial_use_approved and sr.rights_url=rp.rights_url) then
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
 update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=failures+1,last_status=failure,last_checked=now(),valid_items=0,next_due=case when p_status='robots_restricted' or p_http in(401,403) then now()+interval '7 days' when p_http=406 then now()+interval '1 day' else now()+make_interval(mins=>least(1440,60*power(2,least(5,failures+1))::int)) end where source_id=p_source;
 update fx_news_evidence.source_reviews set verification_status=case when p_status='robots_restricted' or p_http in(401,403,429) then 'restricted' else 'unavailable' end,connection_checked_at=now(),valid_items=0,http_status=p_http where source_id=p_source;
 update public.news_sources set last_fetched_at=now(),last_failure_at=now(),last_error=failure,consecutive_failures=consecutive_failures+1,error_count=error_count+1 where id=p_source;
end if;
insert into public.news_source_runs(source_id,trigger,finished_at,status,fetched,inserted,duplicates,queued_for_review,error) values(p_source,'schedule',now(),case when failure is null then 'success' else 'failed' end,valid,added,dup,added,failure);
if rp.endpoint is not null then
 insert into fx_news_evidence.rapid_collection_runs(source_id,endpoint,received_at,fetch_completed_at,status,valid_items,eligible_items,inserted_headlines,sample_title,sample_url) values(p_source,e.endpoint,received_at,collected_at,coalesce(failure,'success'),valid,eligible,fast_count,sample_title,sample_url);
 end if;
return jsonb_build_object('status',coalesce(failure,'success'),'valid',valid,'inserted',added,'duplicates',dup,'live_headlines_added',fast_count);
end $function$;
insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url) values
('treasury.govt.nz','New Zealand Treasury','https://www.treasury.govt.nz/','government','NZ','https://www.treasury.govt.nz/rss-news-feeds'),
('censtatd.gov.hk','Census and Statistics Department','https://www.censtatd.gov.hk/','government','HK','https://www.censtatd.gov.hk/data/en/press_release/rss.xml')
on conflict(domain) do nothing;
with reviewed(domain,endpoint,publisher,directory_url,policy_url,license_id,commercial_scope,attribution,article_pattern,title_pattern,country) as (values
('treasury.govt.nz','https://www.treasury.govt.nz/feeds/data-charts','New Zealand Treasury','https://www.treasury.govt.nz/rss-news-feeds','https://www.treasury.govt.nz/copyright-and-licensing','CC-BY-4.0','First-party Treasury fiscal and economic statistical release metadata, excluding separately licensed and third-party material.','Credit New Zealand Treasury and Crown copyright under CC BY 4.0, link the original and license, identify modifications.','^https://www[.]treasury[.]govt[.]nz/publications/(tax-outturn-data|feu|weu|economic-and-fiscal-update|budget-economic-and-fiscal-update|half-year-economic-and-fiscal-update)/[a-z0-9-]+$','economic update|tax outturn|fiscal update|economic outlook|forecast','NZ'),
('censtatd.gov.hk','https://www.censtatd.gov.hk/data/en/press_release/rss.xml','Census and Statistics Department','https://www.censtatd.gov.hk/data/en/press_release/rss.xml','https://www.censtatd.gov.hk/en/page_31.html','HK-CSD-STATISTICAL-INFORMATION','Specified statistical press releases are expressly authorized for free commercial reuse under C&SD Important Notices paragraphs 2 and 4; listed dataset https://data.gov.hk/en-data/dataset/hk-censtatd-highlights-highlights/resource/67748fc9-ba97-49b8-9945-0b48a034eec8 .','Acknowledge C&SD website as source and Hong Kong SAR Government as rights owner, plus DATA.GOV.HK attribution where applicable; indicate changes.','^https://www[.]censtatd[.]gov[.]hk/en/press_release_detail[.]html[?]id=[0-9]+$','GDP|gross domestic product|inflation|consumer price|employment|unemployment|wage|earnings|trade|retail|production|business receipts|business situation|construction output|direct investment|export|import|economic','HK'))
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country)
select v.domain,v.endpoint,v.publisher,v.directory_url,v.policy_url,v.license_id,'approved_scoped',v.commercial_scope,'Official published RSS; respect robots and access controls; date-level metadata only, not rapid headlines.',v.attribution,'Exclude third-party content, personal data, logos, maps, graphics, photos, unpublished information and separately restricted material. Private editorial review only.','private_review',v.article_pattern,v.title_pattern,v.country from reviewed v join fx_news_evidence.organizations o using(domain) where o.rights_status<>'restricted' and not exists(select 1 from fx_news_evidence.candidate_probes c where c.domain=v.domain and c.state='restricted') on conflict(domain,endpoint) do nothing;
commit;