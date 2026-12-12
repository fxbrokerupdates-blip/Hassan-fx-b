begin;
-- Private endpoint-level rights queue from existing inspection evidence. A public
-- feed or policy link never constitutes commercial-use approval.
create view fx_news_evidence.bulk_feed_review_candidates with (security_invoker=true) as
select p.domain,o.organization,o.category,o.country,u.endpoint,p.checked_at,
 p.policy_urls,
 case when o.rights_status='restricted' or r.verification_status in ('restricted','requires_permission') then 'restricted'
 when e.approved and r.commercial_use_approved and r.verification_status='verified' and e.last_success is not null then 'collecting'
 when fp.active and fp.domain=p.domain and coalesce(r.commercial_use_approved,true) then 'reviewed_policy'
 when jsonb_array_length(p.policy_urls)>0 then 'rights_review'
 else 'rights_evidence_missing' end as stage,
 case when o.category in ('central_bank','government','regulator') then 0 when o.category in ('exchange','institution') then 1 else 2 end as priority
from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
cross join lateral (select distinct value as endpoint from jsonb_array_elements_text(p.feed_urls) where value !~* '(/comments(/|$)|[?&]feed=comments|/podcast(/|$))') u
left join fx_news_evidence.feed_policies fp on fp.endpoint=u.endpoint
left join fx_news_evidence.edge_sources e on e.endpoint=u.endpoint
left join lateral (select sr.verification_status,sr.commercial_use_approved from public.news_sources ns join fx_news_evidence.source_reviews sr on sr.source_id=ns.id where ns.feed_url=u.endpoint order by (sr.verification_status in ('restricted','requires_permission')) desc,sr.source_id limit 1) r on true
where p.state='feed_review';
revoke all on fx_news_evidence.bulk_feed_review_candidates from public,anon,authenticated,service_role;

create table fx_news_evidence.policy_activation_failures(
 endpoint text primary key references fx_news_evidence.feed_policies(endpoint) on delete cascade,
 attempts integer not null default 1, last_sqlstate text not null,
 last_failed_at timestamptz not null default now(), next_due timestamptz not null
);
alter table fx_news_evidence.policy_activation_failures enable row level security;
revoke all on fx_news_evidence.policy_activation_failures from public,anon,authenticated,service_role;

-- One campaign, up to 1,000 approved policies. Subtransactions preserve progress
-- if a malformed/conflicting registration fails; no permission inference.
create or replace function fx_news_evidence.queue_reviewed_policies(p_limit int default 250)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x record; sid uuid; n int:=0; connected int:=0; rejected int:=0; failed int:=0; state_code text;
begin
 if not pg_try_advisory_xact_lock(820005007) then return '{"status":"busy"}'; end if;
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '{"status":"paused"}'; end if;
 for x in select p.* from fx_news_evidence.feed_policies p
 left join fx_news_evidence.policy_activation_failures f using(endpoint)
 where p.active and (f.next_due is null or f.next_due<=now())
 and not exists(select 1 from fx_news_evidence.edge_sources e where e.endpoint=p.endpoint)
 and not exists(select 1 from fx_news_evidence.organizations o where o.domain=p.domain and o.rights_status='restricted')
 order by case when p.category in ('central_bank','government','regulator') then 0 else 1 end,p.reviewed_at,p.endpoint
 limit greatest(1,least(1000,coalesce(p_limit,250))) loop
  n:=n+1; sid:=null;
  begin
   if exists(select 1 from public.news_sources ns join fx_news_evidence.source_reviews r on r.source_id=ns.id
    where ns.feed_url=x.endpoint and (not r.commercial_use_approved or r.verification_status in ('restricted','requires_permission') or r.rights_url is distinct from x.rights_url or r.organization is distinct from x.organization)) then
    rejected:=rejected+1;
    insert into fx_news_evidence.policy_activation_failures(endpoint,last_sqlstate,next_due) values(x.endpoint,'RIGHTS',now()+interval '7 days')
    on conflict(endpoint) do update set attempts=policy_activation_failures.attempts+1,last_sqlstate='RIGHTS',last_failed_at=now(),next_due=excluded.next_due;
    continue;
   end if;
   insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
   values(x.domain,x.organization,'https://'||split_part(x.endpoint,'/',3)||'/',x.category,x.country,x.directory_url) on conflict(domain) do nothing;
   select id into sid from public.news_sources where feed_url=x.endpoint order by id limit 1;
   if sid is null then
    insert into public.news_sources(name,website_url,feed_url,country,source_type,news_type,enabled,trusted,auto_publish,collection_permitted,refresh_minutes,priority)
    values(x.organization||' — Official releases',x.directory_url,x.endpoint,x.country,case when x.category='government' then 'institution' else x.category end,'trading',false,false,false,false,60,60) returning id into sid;
   end if;
   insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes,commercial_use_approved)
   values(sid,x.organization,x.directory_url,x.rights_url,x.rights_notes,true) on conflict(source_id) do nothing;
   if not exists(select 1 from fx_news_evidence.source_reviews r where r.source_id=sid and r.commercial_use_approved and r.rights_url=x.rights_url and r.organization=x.organization and r.verification_status not in ('restricted','requires_permission')) then
    raise exception 'Review does not permit collection' using errcode='42501';
   end if;
   insert into fx_news_evidence.edge_sources(source_id,endpoint,host,approved)
   values(sid,x.endpoint,split_part(x.endpoint,'/',3),true) on conflict do nothing;
   if not found then raise exception 'Endpoint registration conflict' using errcode='23505'; end if;
   insert into fx_news_evidence.candidate_review_queue(domain,state,matched_source,rights_url,aggregator_hits)
   values(x.domain,'endpoint_review',sid,x.rights_url,0) on conflict(domain) do update set state='endpoint_review',matched_source=excluded.matched_source,rights_url=excluded.rights_url,checked_at=now() where candidate_review_queue.state<>'verified_direct_endpoint';
   delete from fx_news_evidence.policy_activation_failures where endpoint=x.endpoint;
   connected:=connected+1;
  exception when others then
   get stacked diagnostics state_code=returned_sqlstate;
   failed:=failed+1;
   insert into fx_news_evidence.policy_activation_failures(endpoint,last_sqlstate,next_due) values(x.endpoint,state_code,now()+interval '1 hour')
   on conflict(endpoint) do update set attempts=policy_activation_failures.attempts+1,last_sqlstate=excluded.last_sqlstate,last_failed_at=now(),next_due=now()+make_interval(hours=>least(168,power(2,least(7,policy_activation_failures.attempts))::int));
  end;
 end loop;
 return jsonb_build_object('reviewed_policies',n,'queued_endpoints',connected,'rights_conflicts',rejected,'failed',failed);
end $fn$;
revoke all on function fx_news_evidence.queue_reviewed_policies(int) from public,anon,authenticated,service_role;

-- Reuse the pinned 250-candidate hosted worker; prioritize previously uninspected
-- official financial organizations, retaining leases, robots checks and quota.
create or replace function public.news_probe_runner_claim() returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '[]'; end if;
 if not pg_try_advisory_xact_lock(820005008) then return '[]'; end if;
 if exists(select 1 from fx_news_evidence.candidate_probes where lease_until>=now()) then return '[]'; end if;
 with due as (
  select p.domain from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
  where p.state in ('pending','retry') and p.next_due<=now() and (p.lease_until is null or p.lease_until<now()) and o.rights_status<>'restricted'
  and not exists(select 1 from fx_news_evidence.candidate_review_queue q where q.domain=p.domain and q.state in ('verified_direct_endpoint','restricted_review','endpoint_review'))
  order by case when o.category in ('central_bank','government','regulator') then 0 when o.category='exchange' then 1 else 2 end,
  case when p.state='pending' then 0 else 1 end,p.next_due,p.batch_no,p.domain limit 250 for update of p skip locked
 ), claimed as (
  update fx_news_evidence.candidate_probes p set lease=gen_random_uuid(),lease_until=now()+interval '30 minutes' from due d where p.domain=d.domain returning p.domain,p.lease
 )
 select coalesce(jsonb_agg(jsonb_build_object('domain',c.domain,'lease',c.lease,'website_url',o.website_url)),'[]') into result from claimed c join fx_news_evidence.organizations o using(domain);
 return result;
end $fn$;
revoke all on function public.news_probe_runner_claim() from public,anon,authenticated;
grant execute on function public.news_probe_runner_claim() to service_role;
commit;
