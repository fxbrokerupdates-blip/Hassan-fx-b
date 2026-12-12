begin;
-- Conservative candidate clusters: exact normalized headline, financial market and UTC date.
-- A match is review evidence, never a claim that independent publications agree.
create view fx_news_evidence.direct_event_candidates with (security_invoker=true) as
select title_fingerprint,market,(original_published_at at time zone 'UTC')::date event_date,
 count(*) article_count,count(distinct source_id) source_count,array_agg(id order by original_published_at,id) article_ids
from public.news_articles
where not is_sample and title_fingerprint is not null and length(title_fingerprint)>=16 and original_published_at is not null
group by title_fingerprint,market,(original_published_at at time zone 'UTC')::date
having count(*)>1;
create view fx_news_evidence.aggregator_event_candidates with (security_invoker=true) as
select title_fingerprint,(seen_at at time zone 'UTC')::date observed_date,count(*) metadata_records,count(distinct domain) observed_domains
from fx_news_evidence.aggregator_articles
where title_fingerprint is not null and length(title_fingerprint)>=16
group by title_fingerprint,(seen_at at time zone 'UTC')::date having count(distinct domain)>1;
revoke all on fx_news_evidence.direct_event_candidates,fx_news_evidence.aggregator_event_candidates from public,anon,authenticated,service_role;
create table fx_news_evidence.article_corrections(
 id bigint generated always as identity primary key,
 article_id uuid not null,
 recorded_at timestamptz not null default now(),
 actor_id uuid,
 previous_publication jsonb not null,
 revised_publication jsonb not null,
 reason text not null check(length(reason) between 1 and 300)
);
alter table fx_news_evidence.article_corrections enable row level security;
revoke all on fx_news_evidence.article_corrections from public,anon,authenticated,service_role;
create function fx_news_evidence.record_article_correction() returns trigger language plpgsql security definer set search_path=pg_catalog as $fn$
begin
if old.status='published' and (old.title,old.summary,old.content,old.original_url,old.source_name,old.status) is distinct from (new.title,new.summary,new.content,new.original_url,new.source_name,new.status) then
 insert into fx_news_evidence.article_corrections(article_id,actor_id,previous_publication,revised_publication,reason)
 values(old.id,auth.uid(),
 jsonb_build_object('title',old.title,'summary',old.summary,'content',old.content,'source_url',old.original_url,'source',old.source_name,'status',old.status),
 jsonb_build_object('title',new.title,'summary',new.summary,'content',new.content,'source_url',new.original_url,'source',new.source_name,'status',new.status),
 case when new.status<>'published' then 'Publication status changed' else 'Published reporting revised' end);
end if;
return new;end $fn$;
revoke all on function fx_news_evidence.record_article_correction() from public,anon,authenticated,service_role;
create trigger fx_news_record_correction after update of title,summary,content,original_url,source_name,status on public.news_articles for each row execute function fx_news_evidence.record_article_correction();
-- Preserve existing approval rights and require manual review of same-headline event candidates.
create or replace function fx_news_evidence.publish_approved(p_limit integer default 10) returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare e record;n integer:=0;
begin
if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) then return 0;end if;
if not pg_try_advisory_xact_lock(788640227) then return 0;end if;
for e in
select a.id,a.title_fingerprint,a.market,a.original_published_at,r.title,r.summary,r.body
from fx_news_evidence.approved_reporting r join public.news_articles a on a.id=r.article_id join fx_news_evidence.source_reviews s on s.source_id=a.source_id
where r.published_at is null and a.status='pending_review' and not a.is_sample and a.original_url=r.evidence_url and a.original_published_at<=now()
and s.commercial_use_approved and s.verification_status='verified' and s.rights_url=r.rights_url
and coalesce(a.needs_review_reason,'') not like 'Potential duplicate event:%'
order by r.approved_at,a.id limit greatest(0,least(25,p_limit)) for update of a skip locked
loop
 if e.title_fingerprint is not null and length(e.title_fingerprint)>=16 and exists(
 select 1 from public.news_articles a where a.id<>e.id and a.status='published' and not a.is_sample and a.title_fingerprint=e.title_fingerprint and a.market is not distinct from e.market and abs(extract(epoch from (a.original_published_at-e.original_published_at)))<=86400
 ) then
 update public.news_articles set needs_review_reason='Potential duplicate event: matching headline and market within 24 hours; editorial review required' where id=e.id;
 continue;
 end if;
 update public.news_articles set title=e.title,summary=e.summary,content=e.body,content_origin='original',status='published',published_at=now(),noindex=true,show_on_home=true,seo_title=left(e.title,70),seo_description=left(e.summary,160),needs_review_reason=null where id=e.id;
 if found then update fx_news_evidence.approved_reporting set published_at=now() where article_id=e.id;n:=n+1;end if;
end loop;
return n;end $fn$;
revoke all on function fx_news_evidence.publish_approved(integer) from public,anon,authenticated,service_role;
commit;