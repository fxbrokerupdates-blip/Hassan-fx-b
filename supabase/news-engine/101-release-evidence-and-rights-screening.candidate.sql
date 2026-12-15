begin;
-- Preserve the original BLS evidence model: RSS may carry a pre-embargo timestamp;
-- receipt must be post-embargo, with official release-document verification separately required.
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 marker:='g.cancelled or g.scheduled_at>received_at or ts<g.scheduled_at';
 if strpos(s,marker)=0 then raise exception 'General embargo checkpoint missing';end if;
 s:=replace(s,marker,'g.cancelled or g.scheduled_at>received_at or (g.publisher=''ONS'' and ts<g.scheduled_at)');
 execute s;
 s:=pg_get_functiondef('public.news_engine_edge_claim(text)'::regprocedure);
 marker:='from fx_news_evidence.scheduled_releases g,fx_news_evidence.source_reviews r,fx_news_evidence.feed_policies f';
 if strpos(s,marker)=0 then raise exception 'General schedule checkpoint missing';end if;
 s:=replace(s,marker,$m$from (select endpoint,min(scheduled_at) scheduled_at,min(minimum_poll_seconds) minimum_poll_seconds,false cancelled from fx_news_evidence.scheduled_releases where not cancelled and scheduled_at>now() and scheduled_at<=now()+make_interval(secs=>minimum_poll_seconds) group by endpoint) g,fx_news_evidence.source_reviews r,fx_news_evidence.feed_policies f$m$);
 execute s;
end $patch$;
-- Persistent evidence of candidate screening, not a licence grant.
create table fx_news_evidence.rights_screening_ledger(
 domain text not null,policy_url text not null,screened_at timestamptz not null default now(),
 observed_state text not null, outcome text not null, evidence_sha256 text, evidence jsonb not null,
 primary key(domain,policy_url)
);
alter table fx_news_evidence.rights_screening_ledger enable row level security;
revoke all on fx_news_evidence.rights_screening_ledger from public,anon,authenticated,service_role;
create function fx_news_evidence.screen_rights_inventory(p_limit integer default 100) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare out_rows jsonb;
begin
 with chosen as(
 select p.* from fx_news_evidence.rights_policy_pages p join fx_news_evidence.organizations o using(domain)
 left join fx_news_evidence.rights_screening_ledger l on l.domain=p.domain and l.policy_url=p.policy_url
 where (l.domain is null or l.observed_state is distinct from p.state or l.evidence_sha256 is distinct from p.evidence_sha256 or l.evidence is distinct from coalesce(p.evidence,'{}'))
 order by case when o.category in ('government','central_bank','regulator') then 0 else 1 end,p.domain,p.policy_url
 limit greatest(1,least(100,coalesce(p_limit,100)))
 ), decisions as(
 select p.*,case
 when p.state='access_restricted' then 'access_restricted'
 when p.state='retry' then 'transport_retry_preserved'
 when p.state='pending' then 'awaiting_authorized_fetch'
 when exists(select 1 from fx_news_evidence.rights_manifest m where m.domain=p.domain and m.policy_url=p.policy_url and m.decision='approved_scoped') then 'existing_scoped_manifest'
 when coalesce(p.evidence->>'restriction_marker','false')='true' then 'restriction_requires_scope_review'
 when coalesce(p.evidence->'license_markers','[]')<>'[]'::jsonb then 'license_scope_requires_verification'
 else 'commercial_scope_unproven' end disposition from chosen p
 ), saved as(
 insert into fx_news_evidence.rights_screening_ledger(domain,policy_url,observed_state,outcome,evidence_sha256,evidence)
 select domain,policy_url,state,disposition,evidence_sha256,coalesce(evidence,'{}') from decisions
 on conflict(domain,policy_url) do update set screened_at=now(),observed_state=excluded.observed_state,outcome=excluded.outcome,evidence_sha256=excluded.evidence_sha256,evidence=excluded.evidence
 returning outcome
 )
 select coalesce(jsonb_object_agg(outcome,n),'{}') into out_rows from (select outcome,count(*) n from saved group by 1) a;
 return out_rows;
end $fn$;
revoke all on function fx_news_evidence.screen_rights_inventory(integer) from public,anon,authenticated,service_role;
-- Reconcile actual BLS receipt evidence and verified publication data; no scheduled value is copied into actual timestamps.
create function fx_news_evidence.sync_release_receipts() returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n int;
begin
 update fx_news_evidence.scheduled_releases g set first_receipt_at=o.fetch_completed_at
 from fx_news_evidence.bls_release_observations o where g.original_url=o.original_url and g.endpoint=o.endpoint
 and g.publisher='BLS' and not g.cancelled and o.fetch_completed_at>=g.scheduled_at and o.fetch_completed_at<=o.received_at and g.first_receipt_at is null;
 update fx_news_evidence.scheduled_releases g set evidence_verified_at=r.evidence_checked_at,published_at=r.published_at,publication_evidence_hash=r.evidence_hash
 from public.news_articles a join fx_news_evidence.approved_reporting r on r.article_id=a.id
 where g.original_url=a.original_url and not g.cancelled and a.status='published' and r.approval_policy<>'editorial'
 and r.evidence_hash~'^[a-f0-9]{64}$' and r.evidence_checked_at>=g.scheduled_at and r.published_at>=r.evidence_checked_at
 and (g.evidence_verified_at,g.published_at,g.publication_evidence_hash) is distinct from (r.evidence_checked_at,r.published_at,r.evidence_hash);
 get diagnostics n=row_count;
 return n;
end $fn$;
revoke all on function fx_news_evidence.sync_release_receipts() from public,anon,authenticated,service_role;
select cron.alter_job(job_id:=jobid,command:='select fx_news_evidence.sync_scheduled_releases(); select fx_news_evidence.sync_release_receipts(); select fx_news_evidence.screen_rights_inventory(100); select fx_news_evidence.refresh_hybrid_metrics()') from cron.job where jobname='fx-news-hybrid-metrics';
commit;