begin;
create table fx_news_evidence.ons_schedule_checks(
 source_id uuid primary key references public.news_sources(id),
 lease uuid not null, attempted_at timestamptz not null default now(), status text not null check(status in ('claimed','success','review','failed')),
 evidence_hash text, record_count integer not null default 0, finished_at timestamptz
);
alter table fx_news_evidence.ons_schedule_checks enable row level security;
revoke all on fx_news_evidence.ons_schedule_checks from public,anon,authenticated,service_role;
grant select,insert,update on fx_news_evidence.ons_schedule_checks to service_role;
grant insert(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,schedule_checked_at,schedule_evidence_hash,minimum_poll_seconds) on fx_news_evidence.scheduled_releases to service_role;
grant update(scheduled_at,schedule_checked_at,schedule_evidence_hash,schedule_url) on fx_news_evidence.scheduled_releases to service_role;
create function fx_news_evidence.parse_ons_upcoming_calendar(p_html text,p_now timestamptz)
returns table(indicator text,reference_period text,original_url text,scheduled_at timestamptz)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare block text; clean text; paths text[]; d text[]; t text[]; month text; yr int; kind text; date0 date; ref_date date; h int; stamp timestamptz; expected_slug text;
begin
 if p_html is null or octet_length(p_html)>2000000 or p_now is null or strpos(p_html,'Release calendar')=0 then return;end if;
 for block in select x[1] from regexp_matches(p_html,'(<li(?:[[:space:]][^>]*)?>[^<]*(?:<(?!/?li(?:[[:space:]>]))[^>]*>[^<]*)*</li>)','gi') x loop
  if length(block)>20000 then continue;end if;
  select array_agg(x[1]) into paths from regexp_matches(block,'href=["''](/releases/[a-z0-9]+)["'']','gi') x;
  if cardinality(paths) is distinct from 1 then continue;end if;
  clean:=btrim(regexp_replace(regexp_replace(block,'<[^>]+>',' ','g'),'[[:space:]]+',' ','g'));
  if clean~*'(provisional|cancelled|not confirmed|postponed)' then continue;end if;
  t:=regexp_match(clean,'^(UK Labour Market|GDP monthly estimate, UK|Index of Production, UK|UK Trade|Consumer price inflation, UK|Retail sales, Great Britain): (January|February|March|April|May|June|July|August|September|October|November|December) ([0-9]{4})[[:space:]]+Release date:','i');
  if t is null then continue;end if;
  d:=regexp_match(clean,'Release date:[[:space:]]*([0-9]{1,2}) ([A-Za-z]+) ([0-9]{4}) ([0-9]{1,2}):([0-9]{2})[[:space:]]*(am|pm)[[:space:]]*[|]?[[:space:]]*Confirmed([[:space:]]|$)','i');
  if d is null then continue;end if;
  kind:=case lower(t[1]) when 'uk labour market' then 'labour' when 'gdp monthly estimate, uk' then 'gdp' when 'index of production, uk' then 'production' when 'uk trade' then 'trade' when 'consumer price inflation, uk' then 'cpi' when 'retail sales, great britain' then 'retail' end;
  month:=lower(t[2]);yr:=t[3]::int;
  expected_slug:=case kind when 'labour' then 'uklabourmarket' when 'gdp' then 'gdpmonthlyestimateuk' when 'production' then 'indexofproductionuk' when 'trade' then 'uktrade' when 'cpi' then 'consumerpriceinflationuk' when 'retail' then 'retailsalesgreatbritain' end||month||yr;
  if paths[1]<>'/releases/'||expected_slug or yr not between 2000 and 2100 then continue;end if;
  begin
   date0:=to_date(d[1]||' '||d[2]||' '||d[3],'DD Month YYYY');
   if lower(to_char(date0,'FMMonth'))<>lower(d[2]) or extract(day from date0)<>d[1]::int or d[4]::int not between 1 and 12 or d[5]::int not between 0 and 59 then continue;end if;
   h:=d[4]::int%12+case lower(d[6]) when 'pm' then 12 else 0 end;
   stamp:=(date0::timestamp+make_interval(hours=>h,mins=>d[5]::int)) at time zone 'Europe/London';
   ref_date:=to_date('01 '||t[2]||' '||t[3],'DD Month YYYY');
  exception when others then continue;end;
  if stamp<=p_now or stamp>p_now+interval '180 days' then continue;end if;
  indicator:=kind;
  reference_period:=case kind when 'labour' then to_char(ref_date-interval '4 months','YYYY-MM')||'/'||to_char(ref_date-interval '2 months','YYYY-MM') else to_char(ref_date,'YYYY-MM') end;
  original_url:='https://www.ons.gov.uk'||paths[1];scheduled_at:=stamp;return next;
 end loop;
end $fn$;
revoke all on function fx_news_evidence.parse_ons_upcoming_calendar(text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function fx_news_evidence.parse_ons_upcoming_calendar(text,timestamptz) to service_role;
create function public.news_ons_schedule_claim(p_source uuid,p_lease uuid) returns boolean
language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
 if not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.feed_policies f using(endpoint)
 where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.approved and e.host='www.ons.gov.uk' and f.active and r.organization='Office for National Statistics' and f.organization=r.organization and r.verification_status='verified' and r.commercial_use_approved and r.rights_url='https://www.ons.gov.uk/help/terms-conditions' and f.rights_url=r.rights_url) then return false;end if;
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return false;end if;
 if exists(select 1 from fx_news_evidence.scheduled_releases where publisher='ONS' and not cancelled and scheduled_at between now()-interval '1 hour' and now()+interval '1 hour') then return false;end if;
 insert into fx_news_evidence.ons_schedule_checks(source_id,lease,attempted_at,status) values(p_source,p_lease,now(),'claimed')
 on conflict(source_id) do update set lease=excluded.lease,attempted_at=now(),status='claimed',record_count=0,evidence_hash=null,finished_at=null
 where ons_schedule_checks.attempted_at<now()-interval '24 hours';
 return found;
end $fn$;
create function public.news_ons_schedule_finish(p_source uuid,p_lease uuid,p_html text,p_hash text) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare h text; n int; source_endpoint text;
begin
 select e.endpoint into source_endpoint from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.feed_policies f using(endpoint)
 where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.approved and e.host='www.ons.gov.uk' and f.active and r.organization='Office for National Statistics' and f.organization=r.organization and r.verification_status='verified' and r.commercial_use_approved and r.rights_url='https://www.ons.gov.uk/help/terms-conditions' and f.rights_url=r.rights_url;
 if source_endpoint is null or not exists(select 1 from fx_news_evidence.ons_schedule_checks where source_id=p_source and lease=p_lease and status='claimed') then raise exception 'Invalid schedule lease';end if;
 if p_html is null or octet_length(p_html)>2000000 then
 update fx_news_evidence.ons_schedule_checks set status='failed',finished_at=now() where source_id=p_source;return '{"status":"failed"}';end if;
 h:=encode(sha256(convert_to(p_html,'UTF8')),'hex');
 if h is distinct from p_hash then raise exception 'Schedule evidence hash mismatch';end if;
 with unique_events as(select p.original_url,min(p.indicator) indicator,min(p.reference_period) reference_period,min(p.scheduled_at) scheduled_at from fx_news_evidence.parse_ons_upcoming_calendar(p_html,now()) p group by p.original_url having count(distinct (p.indicator,p.reference_period,p.scheduled_at))=1)
 insert into fx_news_evidence.scheduled_releases(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,schedule_checked_at,schedule_evidence_hash,minimum_poll_seconds)
 select 'ONS',x.indicator,x.reference_period,x.original_url,source_endpoint,x.scheduled_at,'https://www.ons.gov.uk/releasecalendar?page=1&release-type=type-upcoming',now(),h,3600
 from unique_events x
 on conflict(original_url) do update set scheduled_at=excluded.scheduled_at,schedule_checked_at=excluded.schedule_checked_at,schedule_evidence_hash=excluded.schedule_evidence_hash,schedule_url=excluded.schedule_url
 where scheduled_releases.publisher='ONS' and scheduled_releases.indicator=excluded.indicator and scheduled_releases.reference_period=excluded.reference_period and not scheduled_releases.cancelled and scheduled_releases.first_receipt_at is null and scheduled_releases.published_at is null;
 get diagnostics n=row_count;
 update fx_news_evidence.ons_schedule_checks set status=case when n>0 then 'success' else 'review' end,evidence_hash=h,record_count=n,finished_at=now() where source_id=p_source;
 return jsonb_build_object('status',case when n>0 then 'success' else 'review' end,'confirmed_records',n);
end $fn$;
revoke all on function public.news_ons_schedule_claim(uuid,uuid),public.news_ons_schedule_finish(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.news_ons_schedule_claim(uuid,uuid),public.news_ons_schedule_finish(uuid,uuid,text,text) to service_role;
commit;