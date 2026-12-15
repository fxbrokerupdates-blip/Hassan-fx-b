-- Isolated deployment candidate. Reuses existing restricted HTTP transport; no new hosting.
-- Two exact official feed URLs only; never fetch arbitrary input or follow redirects.
create table if not exists fx_news_evidence.controls (
 singleton boolean primary key default true check(singleton),
 collection_enabled boolean not null default false,
 publishing_enabled boolean not null default false
);
insert into fx_news_evidence.controls(singleton) values(true) on conflict do nothing;
alter table fx_news_evidence.controls enable row level security;
revoke all on fx_news_evidence.controls from public,anon,authenticated;
create table if not exists fx_news_evidence.approved_reporting (
 article_id uuid primary key references public.news_articles(id) on delete cascade,
 title text not null check(length(title) between 8 and 300),
 summary text not null check(length(summary) between 20 and 2000),
 body text not null check(length(body) between 100 and 12000),
 evidence_url text not null check(evidence_url like 'https://%'),
 rights_url text not null check(rights_url like 'https://%'),
 approved_at timestamptz not null default now(),
 published_at timestamptz
);
alter table fx_news_evidence.approved_reporting enable row level security;
revoke all on fx_news_evidence.approved_reporting from public,anon,authenticated;
create or replace function fx_news_evidence.collect_approved(p_feed text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare s public.news_sources%rowtype; response record; stats jsonb; r uuid; started timestamptz:=clock_timestamp(); fail text;
begin
if p_feed not in ('https://apps.bea.gov/rss/rss.xml','https://www.eia.gov/rss/todayinenergy.xml') then raise exception 'Feed not allowlisted';end if;
if not exists(select 1 from fx_news_evidence.controls where singleton and collection_enabled) then return '{"status":"paused"}';end if;
if not pg_try_advisory_xact_lock(hashtextextended('fx-news:'||p_feed,0)) then return '{"status":"busy"}';end if;
select ns.* into s from public.news_sources ns join fx_news_evidence.source_reviews e on e.source_id=ns.id where ns.feed_url=p_feed and ns.enabled and ns.collection_permitted and e.commercial_use_approved and e.verification_status='verified' and ns.next_run_at<=now() limit 1;
if not found then return '{"status":"not_due"}';end if;
insert into public.news_source_runs(source_id,trigger) values(s.id,'schedule') returning id into r;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','8000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','3000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_FOLLOWLOCATION','0');
select * into response from fx_calendar_transport.http_get(p_feed);
perform fx_calendar_transport.http_reset_curlopt();
if response.status<>200 then raise exception 'HTTP %',response.status;end if;
stats:=fx_news_evidence.ingest_official_rss(s.id,response.content);
if coalesce((stats->>'valid_items')::integer,0)=0 then raise exception 'No current valid feed items';end if;
update public.news_source_runs set status='success',finished_at=clock_timestamp(),fetched=(stats->>'valid_items')::int,inserted=(stats->>'inserted')::int,duplicates=(stats->>'duplicates')::int,queued_for_review=(stats->>'inserted')::int where id=r;
update public.news_sources set last_fetched_at=now(),last_success_at=now(),last_error=null,consecutive_failures=0,articles_collected=articles_collected+(stats->>'inserted')::int,next_run_at=now()+make_interval(mins=>greatest(15,refresh_minutes)) where id=s.id;
update fx_news_evidence.source_reviews set connection_checked_at=now(),http_status=200,response_bytes=octet_length(response.content),valid_items=(stats->>'valid_items')::int where source_id=s.id;
return stats||jsonb_build_object('status','success','elapsed_ms',round(extract(epoch from clock_timestamp()-started)*1000));
exception when others then
fail:=left(sqlerrm,300);
perform fx_calendar_transport.http_reset_curlopt();
update public.news_source_runs set status='failed',finished_at=clock_timestamp(),error=fail where id=r;
update public.news_sources set last_fetched_at=now(),last_failure_at=now(),last_error=fail,error_count=error_count+1,consecutive_failures=consecutive_failures+1,next_run_at=now()+make_interval(mins=>least(1440,greatest(15,refresh_minutes)*power(2,least(6,consecutive_failures+1))::int)) where id=s.id;
return jsonb_build_object('status','failed','error',fail);
end;
end $fn$;
create or replace function fx_news_evidence.publish_approved(p_limit integer default 10)
returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n integer;
begin
if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) then return 0;end if;
if not pg_try_advisory_xact_lock(788640227) then return 0;end if;
with eligible as (
select a.id,r.title,r.summary,r.body from fx_news_evidence.approved_reporting r join public.news_articles a on a.id=r.article_id join fx_news_evidence.source_reviews s on s.source_id=a.source_id where r.published_at is null and a.status='pending_review' and not a.is_sample and a.original_url=r.evidence_url and a.original_published_at<=now() and s.commercial_use_approved and s.verification_status='verified' and s.rights_url=r.rights_url order by r.approved_at limit greatest(0,least(25,p_limit)) for update of a skip locked
), changed as (
update public.news_articles a set title=e.title,summary=e.summary,content=e.body,content_origin='original',status='published',published_at=now(),noindex=false,show_on_home=true,seo_title=left(e.title,70),seo_description=left(e.summary,160),needs_review_reason=null from eligible e where a.id=e.id returning a.id
)
update fx_news_evidence.approved_reporting r set published_at=now() from changed c where r.article_id=c.id;
get diagnostics n=row_count;return n;
end $fn$;
revoke all on function fx_news_evidence.collect_approved(text),fx_news_evidence.publish_approved(integer) from public,anon,authenticated;
