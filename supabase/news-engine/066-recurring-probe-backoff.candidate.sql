begin;
CREATE OR REPLACE FUNCTION public.news_probe_finish(p_domain text, p_lease uuid, p_state text, p_http integer, p_robots integer, p_feeds jsonb, p_policies jsonb, p_bytes integer, p_reason text, p_retry integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare j fx_news_evidence.candidate_probes%rowtype;delay int;
begin
select * into j from fx_news_evidence.candidate_probes where domain=p_domain and lease=p_lease and lease_until>=now() for update;
if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
if p_state not in ('retry','feed_review','no_feed','restricted','invalid') or jsonb_typeof(p_feeds) is distinct from 'array' or jsonb_typeof(p_policies) is distinct from 'array' or jsonb_array_length(p_feeds)>12 or jsonb_array_length(p_policies)>12 or p_bytes not between 0 and 1000000 then raise exception 'Invalid result';end if;
if exists(select 1 from (select jsonb_array_elements_text(p_feeds) u union all select jsonb_array_elements_text(p_policies)) t where length(u)>2048 or u!~'^https://[a-zA-Z0-9.-]+/[^[:space:]<>@\\]*$' or lower(regexp_replace(substring(u from '^https://([a-zA-Z0-9.-]+)/'),'^www\.',''))<>p_domain) then raise exception 'Invalid discovery URL';end if;
if p_state='feed_review' and jsonb_array_length(p_feeds)=0 then raise exception 'Feed evidence required';end if;
delay:=greatest(900,least(86400,900*power(2,least(j.attempts,6))::int),coalesce(p_retry,0));
-- Repeated structural failures are not transient and must not monopolize quota.
-- Keep the retry state and respect any longer server Retry-After.
if p_state='retry' and j.state='retry' and j.reason=p_reason then
 if p_reason='response_size' and j.attempts>=2 then delay:=greatest(delay,604800);
 elsif p_reason='transport' and j.attempts>=5 then delay:=greatest(delay,259200);end if;
end if;
update fx_news_evidence.candidate_probes set state=p_state,attempts=attempts+1,checked_at=now(),http_status=p_http,robots_status=p_robots,feed_urls=p_feeds,policy_urls=p_policies,response_bytes=p_bytes,reason=left(p_reason,80),lease=null,lease_until=null,next_due=case when p_state='retry' then now()+make_interval(secs=>delay::double precision) else now()+interval '30 days' end where domain=p_domain;
return jsonb_build_object('status',p_state,'feeds',jsonb_array_length(p_feeds),'policies',jsonb_array_length(p_policies));
end $function$;
-- Apply the same bounded backoff to already observed, unleased retries.
update fx_news_evidence.candidate_probes set next_due=greatest(next_due,checked_at+case when reason='response_size' then interval '7 days' else interval '3 days' end)
where state='retry' and (lease_until is null or lease_until<now()) and checked_at is not null and ((reason='response_size' and attempts>=3) or (reason='transport' and attempts>=6));
commit;