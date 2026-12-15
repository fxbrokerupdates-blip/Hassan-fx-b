begin;
alter table fx_news_evidence.approved_reporting add column approval_policy text not null default 'editorial';
alter table fx_news_evidence.approved_reporting add column evidence_hash text;
alter table fx_news_evidence.approved_reporting add column evidence_checked_at timestamptz;
create table fx_news_evidence.auto_reporting_attempts(
 article_id uuid primary key references public.news_articles(id),
 state text not null check(state in ('claimed','approved','review')),
 lease uuid,lease_until timestamptz,checked_at timestamptz not null default now(),reason text
);
alter table fx_news_evidence.auto_reporting_attempts enable row level security;
revoke all on fx_news_evidence.auto_reporting_attempts from public,anon,authenticated,service_role;
grant select,insert,update on fx_news_evidence.auto_reporting_attempts to service_role;
grant select,insert on fx_news_evidence.approved_reporting to service_role;
create function public.news_auto_report_claim(p_token text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare out_rows jsonb;
begin
if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Unauthorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(820005010) then return '[]';end if;
with due as (
 select a.id,a.title,a.original_url,a.original_published_at from public.news_articles a join fx_news_evidence.source_reviews r on r.source_id=a.source_id
 left join fx_news_evidence.auto_reporting_attempts t on t.article_id=a.id
 where a.status='pending_review' and not a.is_sample and a.original_published_at between now()-interval '14 days' and now()
 and r.organization='Securities and Exchange Commission' and r.commercial_use_approved and r.verification_status='verified'
 and r.rights_url='https://www.sec.gov/about/webmaster-frequently-asked-questions'
 and a.original_url~'^https://www[.]sec[.]gov/newsroom/press-releases/[0-9]{4}-[0-9]+-[a-z0-9-]+$'
 and (a.title='SEC Seeks Candidates for Membership on the Investor Advisory Committee' or a.title='SEC Publishes Staff Report on Capital-Raising Dynamics' or a.title~'^SEC Appoints [A-Za-z .-]{3,80} to Second Term on PCAOB$')
 and (t.article_id is null or t.state='claimed' and t.lease_until<now())
 and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)
 order by a.original_published_at desc limit 3 for update of a skip locked
), claims as (
 insert into fx_news_evidence.auto_reporting_attempts(article_id,state,lease,lease_until) select id,'claimed',gen_random_uuid(),now()+interval '3 minutes' from due
 on conflict(article_id) do update set lease=excluded.lease,lease_until=excluded.lease_until,checked_at=now()
 where auto_reporting_attempts.state='claimed' and auto_reporting_attempts.lease_until<now() returning article_id,lease
)
select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'title',d.title,'url',d.original_url,'date',d.original_published_at,'lease',c.lease)),'[]') into out_rows from due d join claims c on c.article_id=d.id;
return out_rows;end $fn$;
create function public.news_auto_report_finish(p_id uuid,p_lease uuid,p_result jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare a public.news_articles%rowtype;t fx_news_evidence.auto_reporting_attempts%rowtype;policy text;h text;
begin
select * into t from fx_news_evidence.auto_reporting_attempts where article_id=p_id and lease=p_lease and lease_until>=now() and state='claimed' for update;
if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
select * into a from public.news_articles where id=p_id and status='pending_review' and not is_sample for update;
if not found then raise exception 'Article changed';end if;
if p_result->>'status'<>'verified' then
 update fx_news_evidence.auto_reporting_attempts set state='review',lease=null,lease_until=null,checked_at=now(),reason=left(coalesce(p_result->>'reason','verification_failed'),100) where article_id=p_id;
 return '{"status":"review"}';
end if;
policy:=p_result->>'policy';h:=p_result->>'hash';
if policy not in ('sec_iac_v1','sec_capital_report_v1','sec_pcaob_reappointment_v1') or h is null or h!~'^[a-f0-9]{64}$' or p_result->>'url' is distinct from a.original_url
 or length(coalesce(p_result->>'title','')) not between 8 and 150 or length(coalesce(p_result->>'summary','')) not between 25 and 500 or length(coalesce(p_result->>'body','')) not between 250 and 2000
 or not exists(select 1 from fx_news_evidence.source_reviews r where r.source_id=a.source_id and r.commercial_use_approved and r.verification_status='verified' and r.organization='Securities and Exchange Commission' and r.rights_url='https://www.sec.gov/about/webmaster-frequently-asked-questions')
 then raise exception 'Invalid evidence or policy';end if;
insert into fx_news_evidence.approved_reporting(article_id,title,summary,body,evidence_url,rights_url,approval_policy,evidence_hash,evidence_checked_at)
values(p_id,p_result->>'title',p_result->>'summary',p_result->>'body',a.original_url,'https://www.sec.gov/about/webmaster-frequently-asked-questions',policy,h,now()) on conflict(article_id) do nothing;
update fx_news_evidence.auto_reporting_attempts set state='approved',lease=null,lease_until=null,checked_at=now(),reason=policy where article_id=p_id;
return '{"status":"approved"}';end $fn$;
revoke all on function public.news_auto_report_claim(text),public.news_auto_report_finish(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.news_auto_report_claim(text),public.news_auto_report_finish(uuid,uuid,jsonb) to service_role;
commit;
CREATE OR REPLACE FUNCTION fx_news_evidence.publish_approved(p_limit integer DEFAULT 10)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare n integer;
begin
if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) then return 0;end if;
if not pg_try_advisory_xact_lock(788640227) then return 0;end if;
with eligible as (
select a.id,r.title,r.summary,r.body from fx_news_evidence.approved_reporting r join public.news_articles a on a.id=r.article_id join fx_news_evidence.source_reviews s on s.source_id=a.source_id where r.published_at is null and a.status='pending_review' and not a.is_sample and a.original_url=r.evidence_url and a.original_published_at<=now() and s.commercial_use_approved and s.verification_status='verified' and s.rights_url=r.rights_url order by r.approved_at limit greatest(0,least(25,p_limit)) for update of a skip locked
), changed as (
update public.news_articles a set title=e.title,summary=e.summary,content=e.body,content_origin='original',status='published',published_at=now(),noindex=true,show_on_home=true,seo_title=left(e.title,70),seo_description=left(e.summary,160),needs_review_reason=null from eligible e where a.id=e.id returning a.id
)
update fx_news_evidence.approved_reporting r set published_at=now() from changed c where r.article_id=c.id;
get diagnostics n=row_count;return n;
end $function$
;
revoke all on function fx_news_evidence.publish_approved(integer) from public,anon,authenticated,service_role;