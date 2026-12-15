alter table fx_news_evidence.source_reviews add column if not exists http_status integer, add column if not exists response_bytes integer;
update fx_news_evidence.source_reviews set verification_status='requires_permission',rights_url='https://www.snb.ch/en/terms-of-use',rights_notes='Commercial republication not approved; remain disabled.' where organization='Swiss National Bank';
create or replace function fx_news_evidence.ingest_official_rss(p_source uuid,p_xml text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare s public.news_sources%rowtype; item record; ts timestamptz; link text; h text; n integer; valid integer:=0; inserted integer:=0; duplicates integer:=0;
begin
select * into strict s from public.news_sources where id=p_source;
if s.feed_url not in ('https://apps.bea.gov/rss/rss.xml','https://www.eia.gov/rss/todayinenergy.xml','https://www.eia.gov/rss/press_rss.xml') or not exists(select 1 from fx_news_evidence.source_reviews where source_id=p_source) then raise exception 'Source not allowlisted'; end if;
if p_xml is null or octet_length(p_xml)>2000000 or p_xml ~* '<!\s*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then raise exception 'Invalid or unsafe XML'; end if;
for item in select * from xmltable('/*[local-name()="rss"]/*[local-name()="channel"]/*[local-name()="item"]' passing xmlparse(document p_xml) columns title text path '*[local-name()="title"]',url text path '*[local-name()="link"]',pub text path '*[local-name()="pubDate"]') limit 100 loop
link:=split_part(btrim(item.url),'#',1);
if item.title is null or char_length(btrim(item.title)) not between 3 and 300 or item.pub is null or item.pub !~* '(GMT|UTC|EST|EDT|[+-][0-9]{4})$' or link is null or length(link)>2048 then continue; end if;
if (s.feed_url like '%bea.gov/%' and link !~ '^https://(www\.|apps\.)?bea\.gov/') or (s.feed_url like '%eia.gov/%' and link !~ '^https://(www\.)?eia\.gov/') then continue; end if;
begin ts:=item.pub::timestamptz; exception when others then continue; end;
if ts>now()+interval '5 minutes' or ts<now()-interval '30 days' then continue; end if;
valid:=valid+1; h:=md5(link);
insert into public.news_articles(news_type,slug,title,content_origin,source_id,source_name,original_url,original_published_at,country,market,status,needs_review_reason,noindex,dedupe_hash,title_fingerprint,show_on_home)
select 'trading','official-'||h,btrim(item.title),'source_excerpt',s.id,s.name,link,ts,'US',case when s.feed_url like '%bea.gov/%' then 'economic_data' else 'commodities' end,'pending_review','Verify facts, item-level rights, attribution and original editorial content before publishing',true,h,md5(lower(regexp_replace(btrim(item.title),'[^[:alnum:]]','','g'))),false
where not exists(select 1 from public.news_articles where original_url=link)
on conflict do nothing;
get diagnostics n=row_count; inserted:=inserted+n; duplicates:=duplicates+1-n;
end loop;
return jsonb_build_object('valid_items',valid,'inserted',inserted,'duplicates',duplicates);
end $fn$;
revoke all on function fx_news_evidence.ingest_official_rss(uuid,text) from public,anon,authenticated;
