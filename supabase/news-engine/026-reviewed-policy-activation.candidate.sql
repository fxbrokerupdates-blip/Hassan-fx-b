begin;
create table fx_news_evidence.feed_policies(
 endpoint text primary key check(endpoint~'^https://[A-Za-z0-9.-]+/[^[:space:]<>]*$'),
 domain text not null,organization text not null,category text not null check(category in ('central_bank','regulator','institution','government')),
 country text, directory_url text not null,rights_url text not null,rights_notes text not null,
 article_pattern text not null,title_pattern text,upgrade_http boolean not null default false,
 active boolean not null default true,reviewed_at timestamptz not null default now()
);
alter table fx_news_evidence.feed_policies enable row level security;
revoke all on fx_news_evidence.feed_policies from public,anon,authenticated,service_role;
grant select on fx_news_evidence.feed_policies to service_role;
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern,upgrade_http) values
('https://www.ecb.europa.eu/rss/statpress.html','ecb.europa.eu','European Central Bank','central_bank','EU','https://www.ecb.europa.eu/home/html/rss.en.html','https://www.ecb.europa.eu/services/using-our-site/disclaimer/html/index.en.html','ECB first-party statistical releases and accounts only, accurately attributed; modifications disclosed; free source notice if paid content; exclude third-party and named-author documents; individual editorial verification required.','^https://www\.ecb\.europa\.eu/{1,2}press/(stats|accounts)/[a-zA-Z0-9_./~-]+\.en\.html$',null,false),
('https://www.consumerfinance.gov/about-us/newsroom/feed/','consumerfinance.gov','Consumer Financial Protection Bureau','regulator','US','https://www.consumerfinance.gov/about-us/newsroom/','https://www.consumerfinance.gov/privacy/website-privacy-policy/','CFPB-created public-domain information only; attribute source, exclude third-party content and trademarks, editorial verification required.','^https://www\.consumerfinance\.gov/about-us/newsroom/[a-z0-9-]+/?$','mortgage|bank|credit|lending|financial|loan|payments|rule|regulation',false),
('https://www.dol.gov/rss/releases.xml','dol.gov','US Department of Labor','government','US','https://www.dol.gov/rss','https://beta.dol.gov/about/notices/website-content-and-publication-practices/public-domain-copyright-trademarks-patents','Government-created public-domain releases only; credit DOL; exclude third-party material and images; only weekly unemployment insurance claims releases; editorial verification required.','^https://www\.dol\.gov/newsroom/releases/eta/eta[0-9]{8}(-[0-9]+)?/?$','^Unemployment Insurance Weekly Claims Report$',true),
('https://www.ftc.gov/feeds/press-release-competition.xml','ftc.gov','Federal Trade Commission','regulator','US','https://www.ftc.gov/news-events/stay-connected/ftc-rss-feeds','https://search.ftc.gov/policy-notices/website-policy','FTC government-created public-domain press releases only, credit FTC, exclude third-party submissions, logos and images; allegations not treated as findings; item review required.','^https://www\.ftc\.gov/news-events/news/press-releases/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$','merger|acquisition|competition|market|financial|credit|bank|investment',false);
create function fx_news_evidence.queue_reviewed_policies(p_limit int default 250) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x record;sid uuid;n int:=0;connected int:=0;
begin
if not pg_try_advisory_xact_lock(820005007) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '{"status":"paused"}';end if;
for x in select p.* from fx_news_evidence.feed_policies p where p.active and not exists(select 1 from fx_news_evidence.edge_sources e where e.endpoint=p.endpoint) order by p.reviewed_at,p.endpoint limit greatest(1,least(250,p_limit)) loop
 insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
 values(x.domain,x.organization,'https://'||split_part(x.endpoint,'/',3)||'/',x.category,x.country,x.directory_url) on conflict(domain) do nothing;
 select id into sid from public.news_sources where feed_url=x.endpoint order by id limit 1;
 if sid is null then
 insert into public.news_sources(name,website_url,feed_url,country,source_type,news_type,enabled,trusted,auto_publish,collection_permitted,refresh_minutes,priority)
 values(x.organization||' — Official releases',x.directory_url,x.endpoint,x.country,case when x.category='government' then 'institution' else x.category end,'trading',false,false,false,false,60,60) returning id into sid;
 end if;
 insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes,commercial_use_approved)
 values(sid,x.organization,x.directory_url,x.rights_url,x.rights_notes,true) on conflict(source_id) do nothing;
 if exists(select 1 from fx_news_evidence.source_reviews r where r.source_id=sid and r.commercial_use_approved and r.rights_url=x.rights_url and r.verification_status not in ('restricted','requires_permission')) then
 insert into fx_news_evidence.edge_sources(source_id,endpoint,host,approved)
 values(sid,x.endpoint,split_part(x.endpoint,'/',3),true) on conflict do nothing;
 if found then connected:=connected+1;end if;
 insert into fx_news_evidence.candidate_review_queue(domain,state,matched_source,rights_url,aggregator_hits)
 values(x.domain,'endpoint_review',sid,x.rights_url,0) on conflict(domain) do update set state='endpoint_review',matched_source=excluded.matched_source,rights_url=excluded.rights_url,checked_at=now() where candidate_review_queue.state<>'verified_direct_endpoint';
 end if;
 n:=n+1;
end loop;
return jsonb_build_object('reviewed_policies',n,'queued_endpoints',connected);
end $fn$;
create function fx_news_evidence.sync_policy_queue() returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n int;
begin
update fx_news_evidence.candidate_review_queue q set state=case when e.last_success>now()-interval '24 hours' and e.valid_items>0 and r.verification_status='verified' then 'verified_direct_endpoint' when r.verification_status='restricted' then 'restricted_review' else 'endpoint_review' end,checked_at=now()
from fx_news_evidence.feed_policies p join fx_news_evidence.edge_sources e on e.endpoint=p.endpoint join fx_news_evidence.source_reviews r using(source_id)
where q.domain=p.domain and q.matched_source=e.source_id and p.active;
get diagnostics n=row_count;return n;
end $fn$;
revoke all on function fx_news_evidence.queue_reviewed_policies(int),fx_news_evidence.sync_policy_queue() from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.news_engine_edge_claim(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare result jsonb;
begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Not authorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(788640231) then return '[]'::jsonb;end if;
with due as (select distinct on(e.host) e.source_id,e.next_due from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r on r.source_id=e.source_id where e.approved and r.commercial_use_approved and e.next_due<=now() and (e.lease_until is null or e.lease_until<now()) and not exists(select 1 from fx_news_evidence.edge_sources busy where busy.host=e.host and busy.lease_until>=now()) order by e.host,e.next_due,e.source_id),
chosen as (select source_id from due order by next_due limit 3),
claimed as (update fx_news_evidence.edge_sources e set lease=gen_random_uuid(),lease_until=now()+interval '2 minutes' from chosen c where e.source_id=c.source_id returning e.source_id,e.endpoint,e.lease,exists(select 1 from fx_news_evidence.feed_policies p where p.endpoint=e.endpoint and p.active) policy_allowed)
select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
return result;
end $function$;
CREATE OR REPLACE FUNCTION public.news_engine_edge_finish(p_source uuid, p_lease uuid, p_status text, p_http integer, p_xml text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e fx_news_evidence.edge_sources%rowtype; s public.news_sources%rowtype; item record; ts timestamptz; ttl text; url text; h text; n int; valid int:=0; added int:=0; dup int:=0; failure text; category text; pol fx_news_evidence.feed_policies%rowtype;
begin
select * into e from fx_news_evidence.edge_sources where source_id=p_source and lease=p_lease and lease_until>=now() for update;
if not found then raise exception 'Invalid or expired collector lease';end if;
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
end $function$;
revoke all on function public.news_engine_edge_claim(text),public.news_engine_edge_finish(uuid,uuid,text,integer,text) from public,anon,authenticated;
grant execute on function public.news_engine_edge_claim(text),public.news_engine_edge_finish(uuid,uuid,text,integer,text) to service_role;
commit;
select cron.schedule('fx-news-policy-activation','11,41 * * * *','select fx_news_evidence.queue_reviewed_policies(250)') where not exists(select 1 from cron.job where jobname='fx-news-policy-activation');
select cron.schedule('fx-news-policy-state-sync','16,46 * * * *','select fx_news_evidence.sync_policy_queue()') where not exists(select 1 from cron.job where jobname='fx-news-policy-state-sync');
