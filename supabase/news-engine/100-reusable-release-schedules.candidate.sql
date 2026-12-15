begin;
create table fx_news_evidence.scheduled_releases(
 publisher text not null, indicator text not null, reference_period text not null,
 original_url text primary key check(original_url~'^https://'), endpoint text not null references fx_news_evidence.edge_sources(endpoint),
 scheduled_at timestamptz not null, schedule_url text not null check(schedule_url~'^https://'),
 schedule_checked_at timestamptz not null default now(), schedule_sequence integer not null default 0,
 schedule_evidence_hash text check(schedule_evidence_hash~'^[a-f0-9]{64}$'),
 cancelled boolean not null default false,
 minimum_poll_seconds integer not null check(minimum_poll_seconds>=1800),
 embargo_required boolean not null default true, max_document_attempts integer not null default 3 check(max_document_attempts between 1 and 3),
 actual_source_published_at timestamptz, first_receipt_at timestamptz, evidence_verified_at timestamptz,
 published_at timestamptz, browser_received_at timestamptz, audible_started_at timestamptz, publication_evidence_hash text,
 check(actual_source_published_at is null or actual_source_published_at>=scheduled_at),
 check(first_receipt_at is null or first_receipt_at>=scheduled_at)
);
alter table fx_news_evidence.scheduled_releases enable row level security;
revoke all on fx_news_evidence.scheduled_releases from public,anon,authenticated,service_role;
grant select on fx_news_evidence.scheduled_releases to service_role;
insert into fx_news_evidence.scheduled_releases(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,minimum_poll_seconds)
select 'BLS',case when original_url like '%/ppi_%' then 'ppi' else 'ximpim' end,'2026-11',original_url,case when original_url like '%/ppi_%' then 'https://www.bls.gov/feed/ppi.rss' else 'https://www.bls.gov/feed/ximpim.rss' end,scheduled_at,schedule_url,1800
from fx_news_evidence.bls_scheduled_release_gates where original_url in ('https://www.bls.gov/news.release/archives/ppi_12152026.htm','https://www.bls.gov/news.release/archives/ximpim_12172026.htm') on conflict do nothing;
insert into fx_news_evidence.scheduled_releases(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,minimum_poll_seconds)
select 'ONS','labour','2026-08/2026-10','https://www.ons.gov.uk/releases/uklabourmarketdecember2026',endpoint,'2026-12-15 07:00:00+00','https://www.ons.gov.uk/releases/uklabourmarketdecember2026',3600
from fx_news_evidence.edge_sources where host='www.ons.gov.uk' and approved on conflict do nothing;
-- Read the existing independently authenticated official calendar store; no changes to Economic Calendar.
create function fx_news_evidence.sync_scheduled_releases() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare changed int; gated int;
begin
 with mapped as(
 select c.*,case lower(c.name) when 'producer price index' then 'ppi' when 'u.s. import and export price indexes' then 'ximpim' when 'consumer price index' then 'cpi' when 'employment situation' then 'empsit' when 'job openings and labor turnover survey' then 'jolts' end kind
 from public.economic_calendar_collected c
 where provider='BLS' and checked_at>now()-interval '7 days' and event_utc between now()-interval '2 days' and now()+interval '180 days'
 and length(reference) between 4 and 60
 ), rows as(
 select m.*, 'https://www.bls.gov/news.release/archives/'||m.kind||'_'||to_char(m.event_utc at time zone 'America/New_York','MMDDYYYY')||'.htm' url,
 case m.kind when 'ppi' then 'https://www.bls.gov/feed/ppi.rss' when 'ximpim' then 'https://www.bls.gov/feed/ximpim.rss' when 'cpi' then 'https://www.bls.gov/feed/cpi.rss' when 'empsit' then 'https://www.bls.gov/feed/empsit.rss' when 'jolts' then 'https://www.bls.gov/feed/jolts.rss' end feed
 from mapped m where kind is not null
 )
 insert into fx_news_evidence.scheduled_releases(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,schedule_checked_at,schedule_sequence,cancelled,minimum_poll_seconds)
 select 'BLS',x.kind,x.reference,x.url,x.feed,x.event_utc,'https://www.bls.gov/schedule/news_release/bls.ics',x.checked_at,x.sequence,x.cancelled,greatest(1800,pt.interval_seconds)
 from rows x join fx_news_evidence.edge_sources e on e.endpoint=x.feed join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.polling_tiers pt on pt.endpoint=e.endpoint
 where e.approved and pt.enabled and r.commercial_use_approved and r.organization='US Bureau of Labor Statistics'
 on conflict(original_url) do update set scheduled_at=excluded.scheduled_at,schedule_url=excluded.schedule_url,schedule_checked_at=excluded.schedule_checked_at,schedule_sequence=excluded.schedule_sequence,cancelled=excluded.cancelled,reference_period=excluded.reference_period
 where scheduled_releases.publisher='BLS' and scheduled_releases.schedule_sequence<=excluded.schedule_sequence and scheduled_releases.first_receipt_at is null;
 get diagnostics changed=row_count;
 -- A changed calendar date must not silently resurrect the old archive release gate.
 update fx_news_evidence.scheduled_releases s set cancelled=true
 where s.publisher='BLS' and s.first_receipt_at is null and exists(
 select 1 from fx_news_evidence.scheduled_releases t where t.publisher=s.publisher and t.indicator=s.indicator and t.reference_period=s.reference_period and t.original_url<>s.original_url and t.schedule_sequence>s.schedule_sequence and t.schedule_checked_at>s.schedule_checked_at);
 -- Legacy BLS evidence pipeline retains its existing gate table for the two already supported scheduled policies.
 insert into fx_news_evidence.bls_scheduled_release_gates(original_url,scheduled_at,schedule_url)
 select original_url,scheduled_at,schedule_url from fx_news_evidence.scheduled_releases where publisher='BLS' and indicator in ('ppi','ximpim') and not cancelled
 on conflict(original_url) do update set scheduled_at=excluded.scheduled_at,schedule_url=excluded.schedule_url where bls_scheduled_release_gates.scheduled_at is distinct from excluded.scheduled_at;
 get diagnostics gated=row_count;
 return jsonb_build_object('calendar_rows_synced',changed,'legacy_gates_synced',gated);
end $fn$;
revoke all on function fx_news_evidence.sync_scheduled_releases() from public,anon,authenticated,service_role;
-- Align regular collection with schedule without reducing existing poll cadence or clearing transport backoff.
do $patch$
declare s text; start_marker text:='update fx_news_evidence.edge_sources e set next_due=''2026-12-15 07:00:00+00'''; end_marker text:='with due as (select distinct on(e.host)'; i integer;j integer; old_priority text;
begin
 s:=pg_get_functiondef('public.news_engine_edge_claim(text)'::regprocedure);
 i:=strpos(s,start_marker);j:=strpos(s,end_marker);
 if i=0 or j<=i then raise exception 'Expected release gate checkpoint missing';end if;
 s:=substr(s,1,i-1)||$m$
update fx_news_evidence.edge_sources e set next_due=g.scheduled_at
from fx_news_evidence.scheduled_releases g,fx_news_evidence.source_reviews r,fx_news_evidence.feed_policies f
where e.endpoint=g.endpoint and r.source_id=e.source_id and f.endpoint=e.endpoint
and not g.cancelled and g.scheduled_at>now() and g.scheduled_at<=now()+make_interval(secs=>g.minimum_poll_seconds)
and e.approved and f.active and r.commercial_use_approved and r.verification_status='verified' and r.organization=f.organization and r.rights_url=f.rights_url
and e.last_status='success' and e.next_due<=now() and (e.lease_until is null or e.lease_until<now());
$m$||substr(s,j);
 old_priority:=$m$exists(select 1 from fx_news_evidence.bls_scheduled_release_gates g
 where e.endpoint=case when g.original_url like '%/ppi_%' then 'https://www.bls.gov/feed/ppi.rss' else 'https://www.bls.gov/feed/ximpim.rss' end
 and now()>=g.scheduled_at and now()<g.scheduled_at+interval '1 hour') as scheduled_priority$m$;
 if strpos(s,old_priority)=0 then raise exception 'Expected priority checkpoint missing';end if;
 s:=replace(s,old_priority,$m$exists(select 1 from fx_news_evidence.scheduled_releases g where e.endpoint=g.endpoint and not g.cancelled and now()>=g.scheduled_at and now()<g.scheduled_at+interval '1 hour') as scheduled_priority$m$);
 execute s;
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 if strpos(s,'if ts<now()-interval ''30 days'' or ts>now()+interval ''5 minutes'' then continue;end if;')=0 then raise exception 'Expected collector finish checkpoint missing';end if;
 s:=replace(s,'if ts<now()-interval ''30 days'' or ts>now()+interval ''5 minutes'' then continue;end if;',$m$if ts<now()-interval '30 days' or ts>now()+interval '5 minutes' then continue;end if;
 if exists(select 1 from fx_news_evidence.scheduled_releases g where g.original_url=url and g.endpoint=e.endpoint and (g.cancelled or g.scheduled_at>received_at or ts<g.scheduled_at)) then continue;end if;$m$);
 execute s;
end $patch$;
-- Reuse the existing News Engine metrics cron job rather than a new scheduler.
select cron.alter_job(job_id:=jobid,command:='select fx_news_evidence.sync_scheduled_releases(); select fx_news_evidence.refresh_hybrid_metrics()') from cron.job where jobname='fx-news-hybrid-metrics';
commit;