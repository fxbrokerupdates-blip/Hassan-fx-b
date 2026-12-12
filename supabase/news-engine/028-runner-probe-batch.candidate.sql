begin;
create function public.news_probe_runner_claim() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '[]';end if;
if not pg_try_advisory_xact_lock(820005008) then return '[]';end if;
if exists(select 1 from fx_news_evidence.candidate_probes where lease_until>=now()) then return '[]';end if;
with due as (select p.domain from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
where p.state in ('pending','retry') and p.next_due<=now() and (p.lease_until is null or p.lease_until<now()) and o.rights_status<>'restricted'
and not exists(select 1 from fx_news_evidence.candidate_review_queue q where q.domain=p.domain and q.state in ('verified_direct_endpoint','restricted_review','endpoint_review'))
order by p.batch_no,p.next_due,p.domain limit 250 for update of p skip locked),
claimed as (update fx_news_evidence.candidate_probes p set lease=gen_random_uuid(),lease_until=now()+interval '30 minutes' from due d where p.domain=d.domain returning p.domain,p.lease)
select coalesce(jsonb_agg(jsonb_build_object('domain',c.domain,'lease',c.lease,'website_url',o.website_url)),'[]') into result from claimed c join fx_news_evidence.organizations o using(domain);
return result;end $fn$;
create function public.news_probe_runner_finish(p_results jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x jsonb; n int:=0;
begin
if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results)>20 then raise exception 'Invalid batch';end if;
for x in select value from jsonb_array_elements(p_results) loop
perform public.news_probe_finish(x->>'p_domain',(x->>'p_lease')::uuid,x->>'p_state',(x->>'p_http')::int,(x->>'p_robots')::int,x->'p_feeds',x->'p_policies',(x->>'p_bytes')::int,x->>'p_reason',(x->>'p_retry')::int);
n:=n+1;
end loop;
return jsonb_build_object('saved',n);end $fn$;
revoke all on function public.news_probe_runner_claim(),public.news_probe_runner_finish(jsonb) from public,anon,authenticated;
grant execute on function public.news_probe_runner_claim(),public.news_probe_runner_finish(jsonb) to service_role;
commit;