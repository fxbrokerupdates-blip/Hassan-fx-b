begin;
-- Existing calendar workers only: retain one bounded source response for diagnosis,
-- permit at most two attempts in a rolling 24-hour window, never before one hour.
alter table fx_news_evidence.bls_schedule_checks add column recovery_used boolean not null default false,add column response_excerpt text,add column response_bytes integer;
alter table fx_news_evidence.ons_schedule_checks add column recovery_used boolean not null default false;
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('public.news_bls_schedule_claim(uuid,uuid)'::regprocedure);
 marker:='where bls_schedule_checks.attempted_at<now()-interval ''24 hours'';';
 if strpos(s,marker)=0 then raise exception 'BLS schedule claim checkpoint changed';end if;
 s:=replace(s,'finished_at=null'||E'\n where bls_schedule_checks','finished_at=null,recovery_used=(bls_schedule_checks.attempted_at>=now()-interval ''24 hours''),response_excerpt=null,response_bytes=null'||E'\n where bls_schedule_checks');
 s:=replace(s,marker,$m$where bls_schedule_checks.attempted_at<now()-interval '24 hours'
 or (bls_schedule_checks.status in ('review','failed') and not bls_schedule_checks.recovery_used and bls_schedule_checks.attempted_at<=now()-interval '1 hour');$m$);
 execute s;
 s:=pg_get_functiondef('public.news_bls_schedule_finish(uuid,uuid,text,text)'::regprocedure);
 marker:='if h is distinct from p_hash then raise exception ''Calendar evidence hash mismatch'';end if;';
 if strpos(s,marker)=0 then raise exception 'BLS schedule finish checkpoint changed';end if;
 s:=replace(s,marker,marker||$m$
 -- Only official public calendar fields, bounded to 60 KB, retained in private evidence.
 update fx_news_evidence.bls_schedule_checks set response_bytes=octet_length(p_ical),
 response_excerpt=left((select string_agg(line,E'\n' order by ord) from regexp_split_to_table(replace(replace(p_ical,E'\r\n',E'\n'),E'\r',E'\n'),E'\n') with ordinality as l(line,ord) where line~'^(BEGIN:VCALENDAR|END:VCALENDAR|BEGIN:VEVENT|END:VEVENT|SUMMARY[;:]|DTSTART[;:]|UID[;:]|SEQUENCE[;:]|STATUS[;:]|[ \t])'),60000)
 where singleton;$m$);
 execute s;
 s:=pg_get_functiondef('public.news_ons_schedule_claim(uuid,uuid)'::regprocedure);
 marker:='where ons_schedule_checks.attempted_at<now()-interval ''24 hours'';';
 if strpos(s,marker)=0 then raise exception 'ONS schedule claim checkpoint changed';end if;
 s:=replace(s,'finished_at=null'||E'\n where ons_schedule_checks','finished_at=null,recovery_used=(ons_schedule_checks.attempted_at>=now()-interval ''24 hours'')'||E'\n where ons_schedule_checks');
 s:=replace(s,marker,$m$where ons_schedule_checks.attempted_at<now()-interval '24 hours'
 or (ons_schedule_checks.status in ('review','failed') and not ons_schedule_checks.recovery_used and ons_schedule_checks.attempted_at<=now()-interval '1 hour');$m$);
 execute s;
end $patch$;
commit;