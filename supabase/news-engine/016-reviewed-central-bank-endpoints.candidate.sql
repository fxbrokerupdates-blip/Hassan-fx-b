begin;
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
 limit 100
 loop
 ttl:=btrim(regexp_replace(coalesce(item.title,''),'[[:space:]]+',' ','g'));url:=split_part(btrim(coalesce(item.link,'')),'#',1);
 if length(ttl) not between 3 and 300 or length(url)>2048 or item.published is null or item.published!~* '(GMT|UTC|EST|EDT|Z|[+-][0-9]{2}:?[0-9]{2})$' then continue;end if;
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or (e.host='www.rba.gov.au' and url!~'^https://www\.rba\.gov\.au/media-releases/[0-9]{4}/mr-[0-9]{2}-[0-9]{2}\.html$') or (e.host='www.bankofcanada.ca' and url!~'^https://www\.bankofcanada\.ca/[0-9]{4}/[0-9]{2}/[a-z0-9-]+/?$') or e.host not in ('www.gov.uk','www.federalreserve.gov','www.rba.gov.au','www.bankofcanada.ca') then continue;end if;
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
with seeds(name,site,feed,host,org,country,rights,notes) as (values
('Reserve Bank of Australia — Media releases','https://www.rba.gov.au/updates/rss-feeds.html','https://www.rba.gov.au/rss/rss-cb-media-releases.xml','www.rba.gov.au','Reserve Bank of Australia','AU','https://www.rba.gov.au/copyright/','CC BY 4.0 for eligible material; Source: Reserve Bank of Australia [year]; exclude all third-party and excluded materials; no logos; item review required.'),
('Bank of Canada — Press releases','https://www.bankofcanada.ca/rss-feeds/','https://www.bankofcanada.ca/content_type/press-releases/feed/','www.bankofcanada.ca','Bank of Canada','CA','https://www.bankofcanada.ca/terms/','Sections 1 and 2: attribute Bank of Canada and indicate changes; accuracy and no endorsement; paid-service notice if applicable; exclude third-party content and images; item review required.')
), inserted as (
 insert into public.news_sources(name,website_url,feed_url,country,source_type,news_type,enabled,trusted,auto_publish,collection_permitted,refresh_minutes,priority)
 select name,site,feed,country,'central_bank','trading',false,false,false,false,60,60 from seeds x where not exists(select 1 from public.news_sources s where s.feed_url=x.feed) returning id,feed_url
), all_sources as (
 select id,feed_url from inserted union all select s.id,s.feed_url from public.news_sources s join seeds x on x.feed=s.feed_url
), reviews as (
 insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes,commercial_use_approved)
 select distinct on(s.id) s.id,x.org,x.site,x.rights,x.notes,true from all_sources s join seeds x on x.feed=s.feed_url on conflict(source_id) do nothing returning source_id
)
insert into fx_news_evidence.edge_sources(source_id,endpoint,host,approved)
select distinct on(s.id) s.id,x.feed,x.host,true from all_sources s join seeds x on x.feed=s.feed_url on conflict(source_id) do nothing;
commit;