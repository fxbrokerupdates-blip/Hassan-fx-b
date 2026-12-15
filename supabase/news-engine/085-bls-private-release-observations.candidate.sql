begin;
-- Same-day BLS observations are private until the archive's actual embargo is verified.
create table fx_news_evidence.bls_release_observations(
 original_url text primary key,
 source_id uuid not null references public.news_sources(id),
 endpoint text not null,
 feed_title text not null check(length(feed_title) between 3 and 300),
 feed_reported_at timestamptz not null,
 received_at timestamptz not null,
 fetch_completed_at timestamptz not null,
 previous_success_at timestamptz not null,
 feed_evidence_hash text not null check(feed_evidence_hash~'^[a-f0-9]{64}$'),
 check(fetch_completed_at<=received_at and previous_success_at<=fetch_completed_at),
 check(endpoint in ('https://www.bls.gov/feed/cpi.rss','https://www.bls.gov/feed/empsit.rss','https://www.bls.gov/feed/ximpim.rss','https://www.bls.gov/feed/jolts.rss')),
 check(original_url~'^https://www[.]bls[.]gov/news[.]release/archives/(cpi|empsit|ximpim|jolts)_[0-9]{8}[.]htm$')
);
alter table fx_news_evidence.bls_release_observations enable row level security;
revoke all on fx_news_evidence.bls_release_observations from public,anon,authenticated,service_role;
-- Worker RPC is SECURITY INVOKER, existing collector role requires only INSERT on this private table.
grant insert on fx_news_evidence.bls_release_observations to service_role;
create policy bls_observation_worker_insert on fx_news_evidence.bls_release_observations for insert to service_role with check(true);
-- Preserve CPI authorization and add exact official feeds, only when already verified.
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution,enabled)
select f.endpoint,f.organization,f.rights_url,f.article_pattern,f.title_pattern,case when f.endpoint like '%empsit.rss' then 'payroll employment|unemployment rate' else '^$' end,'USD','economic','U.S. Bureau of Labor Statistics',true
from fx_news_evidence.feed_policies f join fx_news_evidence.edge_sources e using(endpoint) join fx_news_evidence.source_reviews r using(source_id)
where f.endpoint in ('https://www.bls.gov/feed/empsit.rss','https://www.bls.gov/feed/ximpim.rss','https://www.bls.gov/feed/jolts.rss') and f.active and e.approved and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.bls.gov/opub/copyright-information.htm' and r.organization=f.organization and e.last_success is not null
on conflict(endpoint) do nothing;
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence)
select endpoint,'low',1800,'https://www.bls.gov/feed/ — official RSS, conservative 30-minute interval; existing host budget and cooldown unchanged'
from fx_news_evidence.rapid_source_policies where endpoint in ('https://www.bls.gov/feed/empsit.rss','https://www.bls.gov/feed/ximpim.rss','https://www.bls.gov/feed/jolts.rss') and enabled on conflict(endpoint) do nothing;
do $gate$
declare s text; old_guard text:='or (ts at time zone ''America/New_York'')::date >= (now() at time zone ''America/New_York'')::date then continue;end if;';
old_observation text:='old_article:=exists(select 1 from public.news_articles where original_url=url);';
new_observation text:=$o$
old_article:=exists(select 1 from public.news_articles where original_url=url);
 -- Exact BLS feed observations only. No public headline here, including CPI.
 if e.host='www.bls.gov' and rp.endpoint is not null and e.endpoint in ('https://www.bls.gov/feed/cpi.rss','https://www.bls.gov/feed/empsit.rss','https://www.bls.gov/feed/ximpim.rss','https://www.bls.gov/feed/jolts.rss')
 and not old_article and e.last_success is not null and collected_at is not null and e.last_success<=collected_at
 and url~rp.article_pattern and ttl~*rp.title_pattern and ts<=received_at
 and (ts at time zone 'America/New_York')::date=(received_at at time zone 'America/New_York')::date
 and exists(select 1 from fx_news_evidence.source_reviews sr where sr.source_id=p_source and sr.organization=rp.organization and sr.commercial_use_approved and sr.verification_status='verified' and sr.rights_url=rp.rights_url) then
 insert into fx_news_evidence.bls_release_observations(original_url,source_id,endpoint,feed_title,feed_reported_at,received_at,fetch_completed_at,previous_success_at,feed_evidence_hash)
 values(url,p_source,e.endpoint,ttl,ts,received_at,collected_at,e.last_success,encode(sha256(convert_to(p_xml,'UTF8')),'hex')) on conflict(original_url) do nothing;
 end if;$o$;
begin
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 if strpos(s,old_guard)=0 or strpos(s,old_observation)=0 then raise exception 'Collector checkpoint changed';end if;
 s:=replace(s,old_guard,'or (ts at time zone ''America/New_York'')::date > (now() at time zone ''America/New_York'')::date or ((ts at time zone ''America/New_York'')::date = (now() at time zone ''America/New_York'')::date and not (e.endpoint in (''https://www.bls.gov/feed/cpi.rss'',''https://www.bls.gov/feed/empsit.rss'',''https://www.bls.gov/feed/ximpim.rss'',''https://www.bls.gov/feed/jolts.rss'') and rp.endpoint is not null)) then continue;end if;');
 s:=replace(s,old_observation,new_observation);
 execute s;
end $gate$;
commit;