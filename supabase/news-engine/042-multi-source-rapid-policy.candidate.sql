begin;
create table fx_news_evidence.rapid_source_policies(endpoint text primary key,organization text not null,rights_url text not null,article_pattern text not null,title_pattern text not null,high_pattern text not null,currency text not null,topic text not null,attribution text not null,enabled boolean not null default true,reviewed_at timestamptz not null default now());
alter table fx_news_evidence.rapid_source_policies enable row level security;
revoke all on fx_news_evidence.rapid_source_policies from public,anon,authenticated;
grant select on fx_news_evidence.rapid_source_policies to service_role;
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution) values
('https://www.federalreserve.gov/feeds/press_monetary.xml','Federal Reserve','https://www.federalreserve.gov/disclaimer.htm','^https://www[.]federalreserve[.]gov/newsevents/pressreleases/monetary[0-9]{8}[a-z]?[.]htm$','^(Federal Reserve issues FOMC statement$|Federal Reserve Board and Federal Open Market Committee release economic projections from the |Minutes of the (Board.s discount rate meetings|Federal Open Market Committee),?|Federal Reserve announces revised tentative schedule of Federal Open Market Committee meetings in )','FOMC statement','USD','central_banks','Federal Reserve — Monetary policy'),
('https://www.bankofcanada.ca/content_type/press-releases/feed/','Bank of Canada','https://www.bankofcanada.ca/terms/','^https://www[.]bankofcanada[.]ca/[0-9]{4}/[0-9]{2}/fad-press-release-[0-9]{4}-[0-9]{2}-[0-9]{2}/?$','^Bank of Canada (maintains|raises|lowers|increases|reduces|cuts|holds) (its )?(policy|target|overnight|interest)','^Bank of Canada','CAD','central_banks','Bank of Canada'),
('https://www.rba.gov.au/rss/rss-cb-media-releases.xml','Reserve Bank of Australia','https://www.rba.gov.au/copyright/','^https://www[.]rba[.]gov[.]au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}[.]html$','^(Statement by the (Monetary Policy Board|Reserve Bank Board|Governor)|Monetary Policy Decision|Appointments to the Payments System Board)$|^Statement by .*Monetary Policy Decision$','Monetary Policy Decision','AUD','central_banks','Source: Reserve Bank of Australia'),
('https://www.bls.gov/feed/cpi.rss','US Bureau of Labor Statistics','https://www.bls.gov/opub/copyright-information.htm','^https://www[.]bls[.]gov/news[.]release/archives/cpi_[0-9]{8}[.]htm$','^CPI for all items (increases|decreases|rises|falls|unchanged|is unchanged)','^CPI','USD','economic','U.S. Bureau of Labor Statistics'),
('https://www.dol.gov/rss/releases.xml','US Department of Labor','https://beta.dol.gov/about/notices/website-content-and-publication-practices/public-domain-copyright-trademarks-patents','^https://www[.]dol[.]gov/newsroom/releases/eta/eta[0-9]{8}(-[0-9]+)?/?$','^Unemployment Insurance Weekly Claims Report$','^Unemployment Insurance','USD','economic','U.S. Department of Labor'),
('https://apps.bea.gov/rss/rss.xml','US Bureau of Economic Analysis','https://www.bea.gov/help/faq/147','^https://www[.]bea[.]gov/news/[0-9]{4}/[a-z0-9-]+$','^(Gross Domestic Product|Personal Income and Outlays|U[.]S[.] International Trade in Goods and Services|U[.]S[.] International Transactions|Real Personal Consumption Expenditures by State and Real Personal Income by State),? ','^(Gross Domestic Product|Personal Income and Outlays|U[.]S[.] International Trade)','USD','economic','U.S. Bureau of Economic Analysis'),
('https://www.eia.gov/rss/press_rss.xml','US Energy Information Administration','https://www.eia.gov/about/copyrights_reuse.php','^https://www[.]eia[.]gov/pressroom/releases/press[0-9]+[.]php$','^EIA (sees|expects|raises|lowers|forecasts|projects|reports|estimates|releases) ','^$','USD','commodity','U.S. Energy Information Administration');
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern,upgrade_http,active) values
('https://apps.bea.gov/rss/rss.xml','bea.gov','US Bureau of Economic Analysis','institution','United States','https://www.bea.gov/resources/for-developers','https://www.bea.gov/help/faq/147','First-party public domain release titles only; exclude third-party content and images; exact dated release URLs; original text, no generated claims.','^https://www[.]bea[.]gov/news/[0-9]{4}/[a-z0-9-]+$','^(Gross Domestic Product|Personal Income and Outlays|U[.]S[.] International Trade in Goods and Services|U[.]S[.] International Transactions|Real Personal Consumption Expenditures by State and Real Personal Income by State)',false,true),
('https://www.eia.gov/rss/press_rss.xml','eia.gov','US Energy Information Administration','institution','United States','https://www.eia.gov/tools/rssfeeds/','https://www.eia.gov/about/copyrights_reuse.php','First-party US government press release titles only; source attribution; exclude third-party materials and images; forecasts remain explicitly labeled by original titles.','^https://www[.]eia[.]gov/pressroom/releases/press[0-9]+[.]php$','^EIA (sees|expects|raises|lowers|forecasts|projects|reports|estimates|releases) ',false,true)
on conflict(endpoint) do nothing;
CREATE OR REPLACE FUNCTION public.news_engine_edge_finish(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e fx_news_evidence.edge_sources%rowtype; s public.news_sources%rowtype; item record; ts timestamptz; ttl text; url text; h text; n int; valid int:=0; added int:=0; dup int:=0; failure text; category text; pol fx_news_evidence.feed_policies%rowtype; received_at timestamptz:=clock_timestamp(); cadence int:=3600; fast_count int:=0; old_article boolean; rp fx_news_evidence.rapid_source_policies%rowtype;
begin
select * into e from fx_news_evidence.edge_sources where source_id=p_source and lease=p_lease and lease_until>=now() for update;
if not found then raise exception 'Invalid or expired collector lease';end if;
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
 old_article:=exists(select 1 from public.news_articles where original_url=url);
 if rp.endpoint is not null and url~rp.article_pattern and ts<=received_at and ttl~*rp.title_pattern and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization=rp.organization and sr.commercial_use_approved and sr.rights_url=rp.rights_url) then
  if exists(select 1 from public.news_live_headlines where original_url=url and title is distinct from ttl) then
   insert into fx_news_evidence.live_headline_corrections(original_url,previous_title,observed_title,observed_at,evidence_sha256) select url,title,ttl,clock_timestamp(),encode(sha256(convert_to(p_xml,'UTF8')),'hex') from public.news_live_headlines where original_url=url and visible on conflict do nothing;
   update public.news_live_headlines set visible=false where original_url=url and visible;
  else
   insert into public.news_live_headlines(source_id,slug,title,source_name,original_url,original_published_at,received_at,evidence_checked_at,published_at,market_impact,currency,topic,is_reobserved,evidence_sha256)
   values(p_source,'official-'||left(h,32),ttl,rp.attribution||case when rp.currency='AUD' then ' '||extract(year from ts)::int::text else '' end,url,ts,received_at,clock_timestamp(),clock_timestamp(),case when ttl~*rp.high_pattern then 'high' else 'medium' end,rp.currency,rp.topic,old_article or ts<received_at-interval '15 minutes',encode(sha256(convert_to(p_xml,'UTF8')),'hex')) on conflict(original_url) do nothing;
   get diagnostics n=row_count;fast_count:=fast_count+n;
  end if;
 end if;
 insert into public.news_articles(news_type,slug,title,content_origin,source_id,source_name,original_url,original_published_at,country,market,status,needs_review_reason,noindex,dedupe_hash,title_fingerprint,show_on_home)
 select 'trading','official-'||left(h,32),ttl,'source_excerpt',s.id,s.name,url,ts,s.country,category,'pending_review','Verify item-level rights, facts, attribution and original reporting',true,h,md5(lower(regexp_replace(ttl,'[^[:alnum:]]','','g'))),false where not exists(select 1 from public.news_articles where original_url=url) on conflict do nothing;
 get diagnostics n=row_count;added:=added+n;dup:=dup+1-n;
 end loop;
 if valid=0 then raise exception 'No current valid feed items';end if;
 exception when others then failure:=left(sqlerrm,120);valid:=0;added:=0;dup:=0;fast_count:=0;end;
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
commit;