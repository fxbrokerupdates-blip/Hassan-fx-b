CREATE OR REPLACE FUNCTION fx_news_evidence.process_candidate_batch(p_limit integer DEFAULT 500)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare result jsonb;
begin
if not pg_try_advisory_xact_lock(820005006) then return '{"status":"busy"}';end if;
with picked as materialized (
 select o.* from fx_news_evidence.organizations o left join fx_news_evidence.candidate_review_queue q using(domain)
 where q.domain is null or q.checked_at<now()-interval '7 days'
 order by case when o.category in ('central_bank','government','exchange','regulator','publisher') then 0 else 1 end,o.domain
 limit greatest(1,least(1000,p_limit))
), reviewed as (
 select p.domain,coalesce(a.hits,0) hits,r.source_id,r.rights_url,r.verification_status,r.commercial_use_approved,r.approved,r.last_success,
 case when r.source_id is not null and r.commercial_use_approved and r.approved and r.verification_status='verified' and r.last_success>now()-interval '24 hours' then 'verified_direct_endpoint'
 when r.verification_status='restricted' or p.rights_status='restricted' then 'restricted_review'
 when r.commercial_use_approved then 'endpoint_review'
 when coalesce(a.hits,0)>0 then 'aggregator_observed_rights_review'
 else 'identity_feed_rights_review' end state
 from picked p
 left join lateral(select count(*)::int hits from fx_news_evidence.aggregator_articles a where a.domain=p.domain and a.last_received>now()-interval '7 days') a on true
 left join lateral(
 select s.source_id,s.rights_url,s.verification_status,s.commercial_use_approved,e.approved,e.last_success
 from fx_news_evidence.source_reviews s join public.news_sources ns on ns.id=s.source_id left join fx_news_evidence.edge_sources e using(source_id)
 where p.domain<>'gov.uk' and lower(regexp_replace(substring(ns.feed_url from '^https://([A-Za-z0-9.-]+)(/|$)'),'^www\.',''))=p.domain
 order by e.last_success desc nulls last,s.source_id limit 1
 ) r on true
), changes as (
 insert into fx_news_evidence.candidate_review_queue(domain,state,matched_source,rights_url,aggregator_hits)
 select domain,state,source_id,rights_url,hits from reviewed
 on conflict(domain) do update set state=excluded.state,matched_source=excluded.matched_source,rights_url=excluded.rights_url,aggregator_hits=excluded.aggregator_hits,checked_at=now()
 returning state
)
select coalesce(jsonb_object_agg(t.state,t.n),'{}'::jsonb) into result from (select state,count(*) n from changes group by state) t;
return result;
end $function$;
revoke all on function fx_news_evidence.process_candidate_batch(int) from public,anon,authenticated,service_role;