begin;
create or replace function fx_news_evidence.parse_bls_ical(p_ical text,p_now timestamptz)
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
  t:=regexp_match(b,E'(?:^|\\n)SUMMARY(?:;LANGUAGE=en(?:-US)?)?:(Producer Price Index|Consumer Price Index|Employment Situation|Job Openings and Labor Turnover Survey|U[.]S[.] Import and Export Price Indexes)(?:(?: for |: )(January|February|March|April|May|June|July|August|September|October|November|December) ([0-9]{4}))?(?:\\n|$)','i');
  u:=regexp_match(b,E'(?:^|\\n)UID:([^\\n]{1,240})(?:\\n|$)');
  if t is null or u is null then continue;end if;
  if (select count(*) from regexp_matches(b,E'(?:^|\\n)DTSTART[;:]','g'))<>1 then continue;end if;
  d:=regexp_match(b,E'(?:^|\\n)DTSTART;TZID=(?:America/New_York|US-Eastern):([0-9]{8})T([0-9]{6})(?:\\n|$)');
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
   period0:=case when t[2] is not null then to_date('01 '||t[2]||' '||t[3],'DD Month YYYY') end;
   seq0:=coalesce(sq[1]::int,0);
  exception when others then continue;end;
  if scheduled_at<p_now-interval '2 days' or scheduled_at>p_now+interval '180 days' or period0>local_date then continue;end if;
  kind:=case lower(t[1]) when 'producer price index' then 'ppi' when 'consumer price index' then 'cpi' when 'employment situation' then 'empsit' when 'job openings and labor turnover survey' then 'jolts' else 'ximpim' end;
  feed:=case kind when 'ximpim' then 'ximpim' else kind end;
  calendar_uid:=u[1];indicator:=kind;reference_period:=coalesce(to_char(period0,'YYYY-MM'),'unconfirmed');schedule_sequence:=seq0;cancelled:=coalesce(upper(status0[1])='CANCELLED',false);
  original_url:='https://www.bls.gov/news.release/archives/'||kind||'_'||to_char(local_date,'MMDDYYYY')||'.htm';
  endpoint:='https://www.bls.gov/feed/'||feed||'.rss';return next;
 end loop;
end $fn$;

do $patch$
declare s text; marker text; sig regprocedure;
begin
 s:=pg_get_functiondef('public.news_bls_schedule_finish(uuid,uuid,text,text)'::regprocedure);
 marker:='scheduled_releases.reference_period=excluded.reference_period';
 if strpos(s,marker)=0 then raise exception 'BLS finish checkpoint missing';end if;
 s:=replace(s,marker,'(scheduled_releases.reference_period=excluded.reference_period or excluded.reference_period=''unconfirmed'' or scheduled_releases.reference_period=''unconfirmed'')');
 s:=replace(s,'set calendar_uid=excluded.calendar_uid,schedule_sequence=excluded.schedule_sequence','set reference_period=case when excluded.reference_period=''unconfirmed'' then scheduled_releases.reference_period else excluded.reference_period end,calendar_uid=excluded.calendar_uid,schedule_sequence=excluded.schedule_sequence');
 execute s;
 foreach sig in array array['public.news_bls_schedule_claim(uuid,uuid)'::regprocedure,'public.news_ons_schedule_claim(uuid,uuid)'::regprocedure] loop
 s:=pg_get_functiondef(sig);
 s:=replace(s,'status in (''review'',''failed'')','status in (''review'',''failed'',''claimed'')');
 execute s;
 end loop;
end $patch$;
-- Reconcile only previously verified exact schedule rows against retained genuine calendar diagnostics.
-- Do not treat the reduced excerpt as a new full-document retrieval or guess reference periods.
with observed as (
 select p.*,c.evidence_hash,c.attempted_at
 from fx_news_evidence.bls_schedule_checks c
 cross join lateral fx_news_evidence.parse_bls_ical(c.response_excerpt,now()) p
 where c.singleton and c.status='review' and c.evidence_hash~'^[a-f0-9]{64}$'
 and c.response_bytes<=2000000 and right(trim(c.response_excerpt),13)='END:VCALENDAR'
), matches as (
 select o.* from observed o
 where not o.cancelled and not exists(select 1 from observed x where x.original_url=o.original_url and (x.calendar_uid,x.scheduled_at,x.schedule_sequence) is distinct from (o.calendar_uid,o.scheduled_at,o.schedule_sequence))
)
update fx_news_evidence.scheduled_releases g set calendar_uid=m.calendar_uid,schedule_sequence=m.schedule_sequence,schedule_evidence_hash=m.evidence_hash,schedule_checked_at=m.attempted_at
from matches m where g.publisher='BLS' and g.original_url=m.original_url and g.endpoint=m.endpoint and g.indicator=m.indicator and g.scheduled_at=m.scheduled_at and not g.cancelled and g.reference_period<>'unconfirmed' and g.schedule_evidence_hash is null;
commit;