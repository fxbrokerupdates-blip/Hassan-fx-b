begin;
-- Official BLS iCalendar subscription: one bounded fetch per host/day.
alter table fx_news_evidence.scheduled_releases add column calendar_uid text;
grant insert(calendar_uid,schedule_sequence,cancelled) on fx_news_evidence.scheduled_releases to service_role;
grant update(calendar_uid,schedule_sequence,cancelled) on fx_news_evidence.scheduled_releases to service_role;
create table fx_news_evidence.bls_schedule_checks(
 singleton boolean primary key default true check(singleton),
 source_id uuid not null references public.news_sources(id), lease uuid not null,
 attempted_at timestamptz not null default now(), status text not null check(status in ('claimed','success','review','failed')),
 evidence_hash text, record_count int not null default 0, finished_at timestamptz
);
alter table fx_news_evidence.bls_schedule_checks enable row level security;
revoke all on fx_news_evidence.bls_schedule_checks from public,anon,authenticated,service_role;
grant select,insert,update on fx_news_evidence.bls_schedule_checks to service_role;
create function fx_news_evidence.parse_bls_ical(p_ical text,p_now timestamptz)
returns table(calendar_uid text,indicator text,reference_period text,scheduled_at timestamptz,schedule_sequence integer,cancelled boolean,original_url text,endpoint text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare unfolded text; b text; t text[]; d text[]; z text[]; u text[]; sq text[]; status0 text[]; dt timestamp; local_date date; period0 date; kind text; seq0 int; feed text;
begin
 if p_ical is null or octet_length(p_ical)>2000000 or p_now is null then return;end if;
 unfolded:=replace(replace(p_ical,E'\r\n',E'\n'),E'\r',E'\n');
 unfolded:=regexp_replace(unfolded,E'\n[ \t]','','g');
 if unfolded!~'^BEGIN:VCALENDAR' or unfolded!~'END:VCALENDAR[[:space:]]*$' then return;end if;
 for b in select x[1] from regexp_matches(unfolded,E'BEGIN:VEVENT\\n(.*?)\\nEND:VEVENT','gs') x loop
  if length(b)>24000 or b~E'(^|\\n)(RRULE|RDATE|EXDATE|RECURRENCE-ID)[;:]' then continue;end if;
  t:=regexp_match(b,E'(?:^|\\n)SUMMARY(?:;LANGUAGE=en(?:-US)?)?:(Producer Price Index|Consumer Price Index|Employment Situation|Job Openings and Labor Turnover Survey|U[.]S[.] Import and Export Price Indexes)(?: for |: )(January|February|March|April|May|June|July|August|September|October|November|December) ([0-9]{4})(?:\\n|$)','i');
  u:=regexp_match(b,E'(?:^|\\n)UID:([^\\n]{1,240})(?:\\n|$)');
  if t is null or u is null then continue;end if;
  if (select count(*) from regexp_matches(b,E'(?:^|\\n)DTSTART[;:]','g'))<>1 then continue;end if;
  d:=regexp_match(b,E'(?:^|\\n)DTSTART;TZID=America/New_York:([0-9]{8})T([0-9]{6})(?:\\n|$)');
  z:=regexp_match(b,E'(?:^|\\n)DTSTART:([0-9]{8})T([0-9]{6})Z(?:\\n|$)');
  if d is null and z is null then continue;end if;
  sq:=regexp_match(b,E'(?:^|\\n)SEQUENCE:([0-9]{1,8})(?:\\n|$)');
  status0:=regexp_match(b,E'(?:^|\\n)STATUS:([^\\n]+)(?:\\n|$)');
  if status0 is not null and upper(status0[1]) not in ('CONFIRMED','CANCELLED') then continue;end if;
  begin
   if d is not null then
    dt:=to_timestamp(d[1]||d[2],'YYYYMMDDHH24MISS')::timestamp;
    if to_char(dt,'YYYYMMDDHH24MISS')<>d[1]||d[2] then continue;end if;
    scheduled_at:=dt at time zone 'America/New_York';
   else
    dt:=to_timestamp(z[1]||z[2],'YYYYMMDDHH24MISS')::timestamp;
    if to_char(dt,'YYYYMMDDHH24MISS')<>z[1]||z[2] then continue;end if;
    scheduled_at:=dt at time zone 'UTC';
   end if;
   local_date:=(scheduled_at at time zone 'America/New_York')::date;
   period0:=to_date('01 '||t[2]||' '||t[3],'DD Month YYYY');
   seq0:=coalesce(sq[1]::int,0);
  exception when others then continue;end;
  if scheduled_at<p_now-interval '2 days' or scheduled_at>p_now+interval '180 days' or period0>local_date then continue;end if;
  kind:=case lower(t[1]) when 'producer price index' then 'ppi' when 'consumer price index' then 'cpi' when 'employment situation' then 'empsit' when 'job openings and labor turnover survey' then 'jolts' else 'ximpim' end;
  feed:=case kind when 'ximpim' then 'ximpim' else kind end;
  calendar_uid:=u[1];indicator:=kind;reference_period:=to_char(period0,'YYYY-MM');schedule_sequence:=seq0;cancelled:=coalesce(upper(status0[1])='CANCELLED',false);
  original_url:='https://www.bls.gov/news.release/archives/'||kind||'_'||to_char(local_date,'MMDDYYYY')||'.htm';
  endpoint:='https://www.bls.gov/feed/'||feed||'.rss';return next;
 end loop;
end $fn$;
revoke all on function fx_news_evidence.parse_bls_ical(text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function fx_news_evidence.parse_bls_ical(text,timestamptz) to service_role;
create function public.news_bls_schedule_claim(p_source uuid,p_lease uuid) returns boolean language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) or not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.approved and e.host='www.bls.gov' and r.organization='US Bureau of Labor Statistics' and r.verification_status='verified' and r.commercial_use_approved and r.rights_url='https://www.bls.gov/opub/copyright-information.htm') then return false;end if;
 if exists(select 1 from fx_news_evidence.scheduled_releases where publisher='BLS' and not cancelled and scheduled_at between now()-interval '1 hour' and now()+interval '1 hour') then return false;end if;
 insert into fx_news_evidence.bls_schedule_checks(singleton,source_id,lease,attempted_at,status) values(true,p_source,p_lease,now(),'claimed')
 on conflict(singleton) do update set source_id=excluded.source_id,lease=excluded.lease,attempted_at=now(),status='claimed',evidence_hash=null,record_count=0,finished_at=null
 where bls_schedule_checks.attempted_at<now()-interval '24 hours';
 return found;
end $fn$;
create function public.news_bls_schedule_finish(p_source uuid,p_lease uuid,p_ical text,p_hash text) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare h text;n int;
begin
 if not exists(select 1 from fx_news_evidence.bls_schedule_checks where singleton and source_id=p_source and lease=p_lease and status='claimed') or not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.host='www.bls.gov' and e.approved and r.organization='US Bureau of Labor Statistics' and r.verification_status='verified' and r.commercial_use_approved and r.rights_url='https://www.bls.gov/opub/copyright-information.htm') then raise exception 'Invalid BLS calendar lease';end if;
 if p_ical is null or octet_length(p_ical)>2000000 then update fx_news_evidence.bls_schedule_checks set status='failed',finished_at=now() where singleton;return '{"status":"failed"}';end if;
 h:=encode(sha256(convert_to(p_ical,'UTF8')),'hex');if h is distinct from p_hash then raise exception 'Calendar evidence hash mismatch';end if;
 with parsed as materialized(select * from fx_news_evidence.parse_bls_ical(p_ical,now())),
 unambiguous as(select p.* from parsed p where not exists(select 1 from parsed q where q.calendar_uid=p.calendar_uid and (q.original_url,q.scheduled_at,q.schedule_sequence,q.cancelled) is distinct from (p.original_url,p.scheduled_at,p.schedule_sequence,p.cancelled))),
 distinct_rows as(select distinct * from unambiguous),
 safe_rows as(select x.*,greatest(1800,pt.interval_seconds) minimum_poll_seconds from distinct_rows x join fx_news_evidence.edge_sources e on e.endpoint=x.endpoint join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.polling_tiers pt on pt.endpoint=e.endpoint where e.approved and pt.enabled and r.commercial_use_approved and r.organization='US Bureau of Labor Statistics' and r.rights_url='https://www.bls.gov/opub/copyright-information.htm')
 insert into fx_news_evidence.scheduled_releases(publisher,indicator,reference_period,original_url,endpoint,scheduled_at,schedule_url,schedule_checked_at,schedule_evidence_hash,calendar_uid,schedule_sequence,cancelled,minimum_poll_seconds)
 select 'BLS',x.indicator,x.reference_period,x.original_url,x.endpoint,x.scheduled_at,'https://www.bls.gov/schedule/news_release/bls.ics',now(),h,x.calendar_uid,x.schedule_sequence,x.cancelled,x.minimum_poll_seconds from safe_rows x
 where not exists(select 1 from safe_rows y where y.original_url=x.original_url and y.calendar_uid<>x.calendar_uid)
 on conflict(original_url) do update set calendar_uid=excluded.calendar_uid,schedule_sequence=excluded.schedule_sequence,cancelled=excluded.cancelled,scheduled_at=excluded.scheduled_at,schedule_url=excluded.schedule_url,schedule_checked_at=excluded.schedule_checked_at,schedule_evidence_hash=excluded.schedule_evidence_hash
 where scheduled_releases.publisher='BLS' and scheduled_releases.indicator=excluded.indicator and scheduled_releases.reference_period=excluded.reference_period and (scheduled_releases.calendar_uid is null or scheduled_releases.calendar_uid=excluded.calendar_uid) and scheduled_releases.schedule_sequence<=excluded.schedule_sequence and scheduled_releases.first_receipt_at is null and scheduled_releases.published_at is null;
 get diagnostics n=row_count;
 update fx_news_evidence.scheduled_releases s set cancelled=true
 where s.publisher='BLS' and s.calendar_uid is not null and s.first_receipt_at is null and s.published_at is null and exists(select 1 from fx_news_evidence.scheduled_releases t where t.publisher='BLS' and t.calendar_uid=s.calendar_uid and t.original_url<>s.original_url and t.schedule_sequence>s.schedule_sequence and t.schedule_checked_at>s.schedule_checked_at);
 update fx_news_evidence.bls_schedule_checks set status=case when n>0 then 'success' else 'review' end,evidence_hash=h,record_count=n,finished_at=now() where singleton;
 return jsonb_build_object('status',case when n>0 then 'success' else 'review' end,'records',n);
end $fn$;
revoke all on function public.news_bls_schedule_claim(uuid,uuid),public.news_bls_schedule_finish(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.news_bls_schedule_claim(uuid,uuid),public.news_bls_schedule_finish(uuid,uuid,text,text) to service_role;
commit;