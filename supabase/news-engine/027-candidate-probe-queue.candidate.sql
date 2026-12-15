begin;
create table fx_news_evidence.candidate_probes(
 domain text primary key references fx_news_evidence.organizations(domain),
 state text not null default 'pending' check(state in ('pending','retry','feed_review','no_feed','restricted','invalid')),
 batch_no int not null, next_due timestamptz not null default now(),
 lease uuid, lease_until timestamptz, attempts int not null default 0,
 checked_at timestamptz, http_status int, robots_status int, feed_urls jsonb not null default '[]',
 policy_urls jsonb not null default '[]', reason text, response_bytes int not null default 0
);
create index candidate_probes_due on fx_news_evidence.candidate_probes(batch_no,state,next_due);
alter table fx_news_evidence.candidate_probes enable row level security;
revoke all on fx_news_evidence.candidate_probes from public,anon,authenticated,service_role;
grant select,update on fx_news_evidence.candidate_probes to service_role;
grant select on fx_news_evidence.organizations to service_role;
create function fx_news_evidence.seed_candidate_probes() returns int language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n int;begin
with ranked as (
 select o.domain,row_number() over(order by case when o.category in ('central_bank','regulator','government','exchange') then 0 when o.category='publisher' then 1 else 2 end,o.domain) as rn
 from fx_news_evidence.organizations o left join fx_news_evidence.candidate_probes p using(domain)
 where p.domain is null and o.rights_status<>'restricted' and not exists(select 1 from fx_news_evidence.candidate_review_queue q where q.domain=o.domain and q.state in ('verified_direct_endpoint','restricted_review','endpoint_review'))
), base as (select coalesce(max(batch_no),0) n from fx_news_evidence.candidate_probes)
insert into fx_news_evidence.candidate_probes(domain,batch_no) select domain,base.n+((rn-1)/250)::int+1 from ranked cross join base on conflict do nothing;
get diagnostics n=row_count;return n;end $fn$;
create function public.news_probe_claim(p_token text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Unauthorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(820005008) then return '[]';end if;
with due as (select p.domain from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
 where p.state in ('pending','retry') and p.next_due<=now() and (p.lease_until is null or p.lease_until<now()) and o.rights_status<>'restricted'
 order by p.batch_no,p.next_due,p.domain limit 8 for update of p skip locked
), claimed as (
 update fx_news_evidence.candidate_probes p set lease=gen_random_uuid(),lease_until=now()+interval '3 minutes' from due d where p.domain=d.domain returning p.domain,p.lease
)
select coalesce(jsonb_agg(jsonb_build_object('domain',c.domain,'lease',c.lease,'website_url',o.website_url)),'[]') into result from claimed c join fx_news_evidence.organizations o using(domain);
return result;end $fn$;
create function public.news_probe_finish(p_domain text,p_lease uuid,p_state text,p_http int,p_robots int,p_feeds jsonb,p_policies jsonb,p_bytes int,p_reason text,p_retry int) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.candidate_probes%rowtype;delay int;
begin
select * into j from fx_news_evidence.candidate_probes where domain=p_domain and lease=p_lease and lease_until>=now() for update;
if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
if p_state not in ('retry','feed_review','no_feed','restricted','invalid') or jsonb_typeof(p_feeds) is distinct from 'array' or jsonb_typeof(p_policies) is distinct from 'array' or jsonb_array_length(p_feeds)>12 or jsonb_array_length(p_policies)>12 or p_bytes not between 0 and 1000000 then raise exception 'Invalid result';end if;
if exists(select 1 from (select jsonb_array_elements_text(p_feeds) u union all select jsonb_array_elements_text(p_policies)) t where length(u)>2048 or u!~'^https://[a-zA-Z0-9.-]+/[^[:space:]<>@\\]*$' or lower(regexp_replace(substring(u from '^https://([a-zA-Z0-9.-]+)/'),'^www\.',''))<>p_domain) then raise exception 'Invalid discovery URL';end if;
if p_state='feed_review' and jsonb_array_length(p_feeds)=0 then raise exception 'Feed evidence required';end if;
delay:=greatest(900,least(86400,900*power(2,least(j.attempts,6))::int),coalesce(p_retry,0));
update fx_news_evidence.candidate_probes set state=p_state,attempts=attempts+1,checked_at=now(),http_status=p_http,robots_status=p_robots,feed_urls=p_feeds,policy_urls=p_policies,response_bytes=p_bytes,reason=left(p_reason,80),lease=null,lease_until=null,next_due=case when p_state='retry' then now()+make_interval(secs=>delay::double precision) else now()+interval '30 days' end where domain=p_domain;
return jsonb_build_object('status',p_state,'feeds',jsonb_array_length(p_feeds),'policies',jsonb_array_length(p_policies));
end $fn$;
revoke all on function public.news_probe_claim(text),public.news_probe_finish(text,uuid,text,int,int,jsonb,jsonb,int,text,int) from public,anon,authenticated;
grant execute on function public.news_probe_claim(text),public.news_probe_finish(text,uuid,text,int,int,jsonb,jsonb,int,text,int) to service_role;
create function fx_news_evidence.invoke_candidate_probe() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
if not pg_try_advisory_xact_lock(820005009) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found then return '{"status":"paused"}';end if;
if not exists(select 1 from fx_news_evidence.candidate_probes where state in ('pending','retry') and next_due<=now() and (lease_until is null or lease_until<now())) then return '{"status":"not_due"}';end if;
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','40000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(regexp_replace(c.invoke_url,'/fx-news-safe-collector$','/fx-news-candidate-probe'),jsonb_build_object('token',c.token)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then perform fx_calendar_transport.http_reset_curlopt();return '{"status":"transport_failed"}';end $fn$;
revoke all on function fx_news_evidence.seed_candidate_probes(),fx_news_evidence.invoke_candidate_probe() from public,anon,authenticated,service_role;
commit;
-- Schedule only after real pinned transport acceptance, not at installation.
