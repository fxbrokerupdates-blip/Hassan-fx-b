-- Safe collector candidate: no database network request to publisher URLs.
-- Collection and publication remain independent, and new sources start disabled.
create table if not exists fx_news_evidence.edge_config (
 singleton boolean primary key default true check(singleton),
 invoke_url text check(invoke_url ~ '^https://[a-z]{20}\.supabase\.co/functions/v1/fx-news-safe-collector$'),
 token text not null default encode(extensions.gen_random_bytes(32),'hex'),
 enabled boolean not null default false
);
alter table fx_news_evidence.edge_config enable row level security;
revoke all on fx_news_evidence.edge_config from public,anon,authenticated;
insert into fx_news_evidence.edge_config(singleton) values(true) on conflict do nothing;
create table if not exists fx_news_evidence.edge_sources (
 source_id uuid primary key references public.news_sources(id),
 endpoint text not null unique,
 host text not null,
 approved boolean not null default false,
 next_due timestamptz not null default now(),
 lease uuid,
 lease_until timestamptz,
 failures integer not null default 0,
 last_status text,
 last_checked timestamptz,
 last_success timestamptz,
 valid_items integer not null default 0
);
alter table fx_news_evidence.edge_sources enable row level security;
revoke all on fx_news_evidence.edge_sources from public,anon,authenticated;
with seeds(name,site,feed,host,org,country,kind,rights,notes) as (values
('Federal Reserve — Monetary policy','https://www.federalreserve.gov/feeds/feeds.htm','https://www.federalreserve.gov/feeds/press_monetary.xml','www.federalreserve.gov','Federal Reserve','US','central_bank','https://www.federalreserve.gov/disclaimer.htm','Board-created material only; source attribution required; third-party content excluded.'),
('HM Treasury — News','https://www.gov.uk/search/news-and-communications?organisations%5B%5D=hm-treasury','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D=hm-treasury','www.gov.uk','HM Treasury','GB','institution','https://www.gov.uk/help/reuse-govuk-content','Open Government Licence v3.0 unless otherwise stated; retain attribution and exclude third-party content.'),
('HM Revenue & Customs — News','https://www.gov.uk/search/news-and-communications?organisations%5B%5D=hm-revenue-customs','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D=hm-revenue-customs','www.gov.uk','HM Revenue & Customs','GB','institution','https://www.gov.uk/help/reuse-govuk-content','Open Government Licence v3.0 unless otherwise stated; retain attribution and exclude third-party content.'),
('Department for Business and Trade — News','https://www.gov.uk/search/news-and-communications?organisations%5B%5D=department-for-business-and-trade','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D=department-for-business-and-trade','www.gov.uk','Department for Business and Trade','GB','institution','https://www.gov.uk/help/reuse-govuk-content','Open Government Licence v3.0 unless otherwise stated; retain attribution and exclude third-party content.'),
('Competition and Markets Authority — News','https://www.gov.uk/search/news-and-communications?organisations%5B%5D=competition-and-markets-authority','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D=competition-and-markets-authority','www.gov.uk','Competition and Markets Authority','GB','regulator','https://www.gov.uk/help/reuse-govuk-content','Open Government Licence v3.0 unless otherwise stated; retain attribution and exclude third-party content.'),
('UK Export Finance — News','https://www.gov.uk/search/news-and-communications?organisations%5B%5D=uk-export-finance','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D=uk-export-finance','www.gov.uk','UK Export Finance','GB','institution','https://www.gov.uk/help/reuse-govuk-content','Open Government Licence v3.0 unless otherwise stated; retain attribution and exclude third-party content.')
), inserted as (
 insert into public.news_sources(name,website_url,feed_url,country,source_type,news_type,enabled,trusted,auto_publish,collection_permitted,refresh_minutes,priority)
 select name,site,feed,country,kind,'trading',false,false,false,false,60,60 from seeds x where not exists(select 1 from public.news_sources s where s.feed_url=x.feed) returning id,feed_url
), all_sources as (
 select id,feed_url from inserted union all select s.id,s.feed_url from public.news_sources s join seeds x on x.feed=s.feed_url
), reviews as (
 insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes,commercial_use_approved)
 select distinct on (s.id) s.id,x.org,x.site,x.rights,x.notes,true from all_sources s join seeds x on x.feed=s.feed_url on conflict(source_id) do nothing returning source_id
)
insert into fx_news_evidence.edge_sources(source_id,endpoint,host,approved)
select distinct on(s.id) s.id,x.feed,x.host,true from all_sources s join seeds x on x.feed=s.feed_url on conflict(source_id) do nothing;
grant usage on schema fx_news_evidence to service_role;
grant select on fx_news_evidence.edge_config to service_role;
grant select,update on fx_news_evidence.edge_sources,fx_news_evidence.source_reviews to service_role;
create or replace function public.news_engine_edge_claim(p_token text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Not authorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(788640231) then return '[]'::jsonb;end if;
with due as (select distinct on(e.host) e.source_id,e.next_due from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r on r.source_id=e.source_id where e.approved and r.commercial_use_approved and e.next_due<=now() and (e.lease_until is null or e.lease_until<now()) order by e.host,e.next_due,e.source_id),
chosen as (select source_id from due order by next_due limit 3),
claimed as (update fx_news_evidence.edge_sources e set lease=gen_random_uuid(),lease_until=now()+interval '2 minutes' from chosen c where e.source_id=c.source_id returning e.source_id,e.endpoint,e.lease)
select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
return result;
end $fn$;
create or replace function public.news_engine_edge_finish(p_source uuid,p_lease uuid,p_status text,p_http int,p_xml text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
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
 if (e.host='www.federalreserve.gov' and url!~'^https://(www\.)?federalreserve\.gov/') or (e.host='www.gov.uk' and url!~'^https://www\.gov\.uk/government/') or e.host not in ('www.gov.uk','www.federalreserve.gov') then continue;end if;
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
end $fn$;
revoke all on function public.news_engine_edge_claim(text),public.news_engine_edge_finish(uuid,uuid,text,int,text) from public,anon,authenticated;
grant execute on function public.news_engine_edge_claim(text),public.news_engine_edge_finish(uuid,uuid,text,int,text) to service_role;
create or replace function fx_news_evidence.invoke_edge_collector()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
if not pg_try_advisory_xact_lock(788640232) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found or c.invoke_url is null then return '{"status":"paused"}';end if;
-- The request target is our own exact project function URL. Never send the token to a publisher.
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','25000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(c.invoke_url,jsonb_build_object('token',c.token));
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();
return '{"status":"transport_failed"}'::jsonb;
end $fn$;
revoke all on function fx_news_evidence.invoke_edge_collector() from public,anon,authenticated,service_role;
