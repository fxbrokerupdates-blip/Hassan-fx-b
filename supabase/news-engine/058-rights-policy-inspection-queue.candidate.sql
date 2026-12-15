begin;
create table fx_news_evidence.rights_policy_pages(
 domain text not null references fx_news_evidence.organizations(domain),
 policy_url text not null,
 state text not null default 'pending' check(state in ('pending','retry','review','access_restricted')),
 lease uuid,lease_until timestamptz, attempts integer not null default 0,
 next_due timestamptz not null default now(), checked_at timestamptz,
 http_status int, robots_status int, evidence_sha256 text, evidence jsonb not null default '{}',
 primary key(domain,policy_url),
 check(policy_url ~ '^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$' and length(policy_url)<=2048),
 check(lower(regexp_replace(split_part(policy_url,'/',3),'^www[.]',''))=domain),
 check(evidence_sha256 is null or evidence_sha256~'^[a-f0-9]{64}$')
);
create index rights_policy_pages_due on fx_news_evidence.rights_policy_pages(state,next_due);
alter table fx_news_evidence.rights_policy_pages enable row level security;
revoke all on fx_news_evidence.rights_policy_pages from public,anon,authenticated,service_role;
grant select,update on fx_news_evidence.rights_policy_pages to service_role;
create table fx_news_evidence.rights_worker_budget(singleton boolean primary key default true check(singleton),utc_day date,claimed int not null default 0 check(claimed between 0 and 1000),next_claim timestamptz);
insert into fx_news_evidence.rights_worker_budget(singleton) values(true);
alter table fx_news_evidence.rights_worker_budget enable row level security;
revoke all on fx_news_evidence.rights_worker_budget from public,anon,authenticated,service_role;
grant select,update on fx_news_evidence.rights_worker_budget to service_role;
create function fx_news_evidence.seed_rights_policy_pages() returns int language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n int;
begin
 with urls as(
 select p.domain,u.value url from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
 cross join lateral jsonb_array_elements_text(p.policy_urls) u(value)
 where p.state='feed_review' and o.rights_status<>'restricted'
 and u.value~* '/(copyright|terms[-_]?of[-_]?use|terms[-_]?and[-_]?conditions|legal[-_]?notice|website[-_]?policy|disclaimer|licen[cs]e|legal)([./?_-]|$)'
 union
 select m.domain,m.policy_url from fx_news_evidence.rights_manifest m join fx_news_evidence.organizations o using(domain)
 where o.rights_status<>'restricted'
 )
 insert into fx_news_evidence.rights_policy_pages(domain,policy_url)
 select domain,url from urls where url~'^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$' and length(url)<=2048
 and lower(regexp_replace(split_part(url,'/',3),'^www[.]',''))=domain
 on conflict do nothing;
 get diagnostics n=row_count; return n;
end $fn$;
revoke all on function fx_news_evidence.seed_rights_policy_pages() from public,anon,authenticated,service_role;
create function public.news_rights_page_claim() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare b fx_news_evidence.rights_worker_budget%rowtype;today date:=(now() at time zone 'UTC')::date;used int;n int;result jsonb;
begin
 if not pg_try_advisory_xact_lock(820005058) then return '[]';end if;
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '[]';end if;
 select * into b from fx_news_evidence.rights_worker_budget where singleton for update;
 used:=case when b.utc_day=today then b.claimed else 0 end;
 if used>=1000 or b.next_claim>now() then return '[]';end if;
 with due as(
 select distinct on(q.domain) q.domain,q.policy_url,q.next_due from fx_news_evidence.rights_policy_pages q
 join fx_news_evidence.organizations o using(domain)
 where q.state in ('pending','retry') and q.next_due<=now() and (q.lease_until is null or q.lease_until<now()) and o.rights_status<>'restricted'
 and not exists(select 1 from fx_news_evidence.rights_policy_pages busy where busy.domain=q.domain and busy.lease_until>=now())
 order by q.domain,q.next_due,q.policy_url
 ), chosen as(
 select q.domain,q.policy_url from fx_news_evidence.rights_policy_pages q join due d using(domain,policy_url)
 join fx_news_evidence.organizations o using(domain)
 order by case when o.category in ('central_bank','government','regulator') then 0 else 1 end,q.next_due,q.domain
 limit least(250,1000-used) for update of q skip locked
 ), claimed as(
 update fx_news_evidence.rights_policy_pages q set lease=gen_random_uuid(),lease_until=now()+interval '30 minutes'
 from chosen c where q.domain=c.domain and q.policy_url=c.policy_url returning q.domain,q.policy_url,q.lease
 )
 select coalesce(jsonb_agg(jsonb_build_object('domain',c.domain,'policy_url',c.policy_url,'lease',c.lease,'publisher',o.organization)),'[]') into result from claimed c join fx_news_evidence.organizations o using(domain);
 n:=jsonb_array_length(result);
 update fx_news_evidence.rights_worker_budget set utc_day=today,claimed=used+n,next_claim=now()+interval '10 minutes' where singleton;
 return result;
end $fn$;
create function public.news_rights_page_finish(p_results jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare x jsonb; n int:=0; skipped int:=0; st text; ev jsonb; code int; robots int; sha text;
begin
 if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results) not between 1 and 20 then raise exception 'Invalid rights result batch';end if;
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Paused';end if;
 for x in select value from jsonb_array_elements(p_results) loop
 begin
  st:=x->>'state'; ev:=x->'evidence'; code:=(x->>'http_status')::int; robots:=(x->>'robots_status')::int;sha:=x->>'sha256';
  if st is null or st not in ('retry','review','access_restricted') or jsonb_typeof(ev) is distinct from 'object' or octet_length(ev::text)>3000 or (st='review' and (code is distinct from 200 or sha is null or sha!~'^[a-f0-9]{64}$')) then raise exception 'Invalid policy metadata';end if;
  if exists(select 1 from jsonb_object_keys(ev) k where k not in ('license_markers','commercial_marker','restriction_marker','attribution_marker','third_party_marker','publisher_marker','reason','bytes')) then raise exception 'Unexpected evidence field';end if;
  update fx_news_evidence.rights_policy_pages set state=st,attempts=attempts+1,checked_at=now(),http_status=code,robots_status=robots,evidence_sha256=sha,evidence=ev,lease=null,lease_until=null,
  next_due=case when st='retry' then now()+make_interval(hours=>least(168,power(2,least(attempts,7))::int)) else now()+interval '30 days' end
  where domain=x->>'domain' and policy_url=x->>'policy_url' and lease=(x->>'lease')::uuid and lease_until>=now();
  if found then n:=n+1;else skipped:=skipped+1;end if;
 exception when others then skipped:=skipped+1;
 end;
 end loop;
 return jsonb_build_object('saved',n,'skipped',skipped);
end $fn$;
revoke all on function public.news_rights_page_claim(),public.news_rights_page_finish(jsonb) from public,anon,authenticated;
grant execute on function public.news_rights_page_claim(),public.news_rights_page_finish(jsonb) to service_role;
select fx_news_evidence.seed_rights_policy_pages();
select cron.schedule('fx-news-rights-page-seed','8,38 * * * *','select fx_news_evidence.seed_rights_policy_pages()') where not exists(select 1 from cron.job where jobname='fx-news-rights-page-seed');
commit;
