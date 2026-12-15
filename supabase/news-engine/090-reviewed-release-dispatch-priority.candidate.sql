begin;
-- Respect existing host leases and transport/robots cooldowns. A successful
-- empty-feed parse is not a network failure; only a reviewed scheduled
-- release can restore its normal 30-minute cadence during the event window.
do $gate$
declare s text;
old_marker text:='with due as (select distinct on(e.host) e.source_id,e.next_due';
new_marker text:=$m$
update fx_news_evidence.edge_sources e
set next_due=now()
from fx_news_evidence.bls_scheduled_release_gates g,
 fx_news_evidence.source_reviews r,
 fx_news_evidence.rapid_source_policies rp,
 fx_news_evidence.polling_tiers pt
where e.endpoint=case when g.original_url like '%/ppi_%' then 'https://www.bls.gov/feed/ppi.rss' else 'https://www.bls.gov/feed/ximpim.rss' end
 and r.source_id=e.source_id and rp.endpoint=e.endpoint and pt.endpoint=e.endpoint
 and rp.enabled and pt.enabled and pt.interval_seconds>=1800 and e.approved
 and r.commercial_use_approved and r.organization=rp.organization and r.rights_url=rp.rights_url
 and r.verification_status='unavailable' and e.last_status='No current valid feed items'
 and e.last_success is not null and e.last_checked<=now()-make_interval(secs=>pt.interval_seconds)
 and (e.lease_until is null or e.lease_until<now()) and e.next_due>now()
 and now()>=g.scheduled_at and now()<g.scheduled_at+interval '1 hour';
with due as (select distinct on(e.host) e.source_id,e.next_due,
 exists(select 1 from fx_news_evidence.bls_scheduled_release_gates g
 where e.endpoint=case when g.original_url like '%/ppi_%' then 'https://www.bls.gov/feed/ppi.rss' else 'https://www.bls.gov/feed/ximpim.rss' end
 and now()>=g.scheduled_at and now()<g.scheduled_at+interval '1 hour') as scheduled_priority$m$;
begin
 s:=pg_get_functiondef('public.news_engine_edge_claim(text)'::regprocedure);
 if strpos(s,old_marker)=0 or strpos(s,'order by e.host,e.next_due,e.source_id')=0 or strpos(s,'order by next_due limit 3')=0 then raise exception 'Collector dispatch checkpoint changed';end if;
 s:=replace(s,old_marker,new_marker);
 s:=replace(s,'order by e.host,e.next_due,e.source_id','order by e.host,scheduled_priority desc,e.next_due,e.source_id');
 s:=replace(s,'order by next_due limit 3','order by scheduled_priority desc,next_due limit 3');
 execute s;
end $gate$;
commit;