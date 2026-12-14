begin;
-- Reviewed 15 December 2026 release gate (ONS calendar, 07:00 GMT).
-- Do not synthesize a release or a receipt. Delay the preceding hourly poll
-- if it falls inside the last hour before the release; retain all backoff.
do $gate$
declare s text; old_marker text:='with due as (select distinct on(e.host) e.source_id,e.next_due,';
begin
 s:=pg_get_functiondef('public.news_engine_edge_claim(text)'::regprocedure);
 if strpos(s,old_marker)=0 then raise exception 'Collector claim checkpoint changed';end if;
 s:=replace(s,old_marker,$m$
update fx_news_evidence.edge_sources e set next_due='2026-12-15 07:00:00+00'
from fx_news_evidence.source_reviews r,fx_news_evidence.feed_policies f
where e.source_id=r.source_id and e.endpoint=f.endpoint and e.host='www.ons.gov.uk'
and e.approved and f.active and r.commercial_use_approved and r.verification_status='verified'
and r.organization='Office for National Statistics' and f.organization=r.organization and f.rights_url=r.rights_url
and e.last_status='success' and e.next_due<=now() and (e.lease_until is null or e.lease_until<now())
and now()>='2026-12-15 06:00:00+00' and now()<'2026-12-15 07:00:00+00';
with due as (select distinct on(e.host) e.source_id,e.next_due,$m$);
 execute s;
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 old_marker:='if ts<now()-interval ''30 days'' or ts>now()+interval ''5 minutes'' then continue;end if;';
 if strpos(s,old_marker)=0 then raise exception 'Collector finish checkpoint changed';end if;
 s:=replace(s,old_marker,old_marker||$m$
 if e.host='www.ons.gov.uk' and (ts>received_at or (url in ('https://www.ons.gov.uk/releases/uklabourmarketdecember2026','https://www.ons.gov.uk/employmentandlabourmarket/peopleinwork/employmentandemployeetypes/bulletins/uklabourmarket/december2026') and (received_at<'2026-12-15 07:00:00+00' or ts<'2026-12-15 07:00:00+00'))) then continue;end if;$m$);
 -- On successful ONS feed ingestion preserve the existing two-minute lease
 -- for the bounded document stage; no extra claim or accelerated polling.
 old_marker:='update fx_news_evidence.edge_sources set lease=null,lease_until=null,failures=0,last_status=''success''';
 if strpos(s,old_marker)=0 then raise exception 'Collector success checkpoint changed';end if;
 s:=replace(s,old_marker,'update fx_news_evidence.edge_sources set lease=case when e.host=''www.ons.gov.uk'' then p_lease end,lease_until=case when e.host=''www.ons.gov.uk'' then e.lease_until end,failures=0,last_status=''success''');
 execute s;
end $gate$;
-- Official schedule: https://www.ons.gov.uk/releases/uklabourmarketdecember2026
commit;