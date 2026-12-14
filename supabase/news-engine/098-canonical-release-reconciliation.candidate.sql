begin;
create table fx_news_evidence.release_identity_links(
 article_id uuid primary key references public.news_articles(id),
 publisher text not null, indicator text not null, reference_period text not null,
 revision integer not null check(revision>=0),
 canonical_article_id uuid not null references public.news_articles(id),
 original_url text not null, disposition text not null check(disposition in ('canonical','duplicate','revision_review')),
 recorded_at timestamptz not null default now(),
 reason text not null
);
alter table fx_news_evidence.release_identity_links enable row level security;
revoke all on fx_news_evidence.release_identity_links from public,anon,authenticated,service_role;
create unique index news_release_identity_canonical_idx on fx_news_evidence.release_identity_links(publisher,indicator,reference_period,revision) where disposition='canonical';
-- Exact reviewed October GDP release, not a generic fuzzy title match.
do $reconcile$
declare keep_id uuid; duplicate_id uuid;
begin
 select a.id into keep_id from public.news_articles a join fx_news_evidence.approved_reporting r on r.article_id=a.id
 where a.original_url='https://www.ons.gov.uk/releases/gdpmonthlyestimateukoctober2026timeseries' and a.status='published' and r.evidence_hash='b4b5d88fd87beb33e258eaeecafe3f9f33cd56b16d63cd0cb097ed5da65dce17' and a.original_published_at='2026-12-11 07:00:00+00' for update of a;
 select a.id into duplicate_id from public.news_articles a join fx_news_evidence.approved_reporting r on r.article_id=a.id
 where a.original_url='https://www.ons.gov.uk/releases/gdpmonthlyestimateukoctober2026' and a.status='published' and a.original_published_at='2026-12-11 07:00:00+00' and r.approval_policy='editorial' for update of a;
 if keep_id is null or duplicate_id is null then return;end if;
 insert into fx_news_evidence.release_identity_links(article_id,publisher,indicator,reference_period,revision,canonical_article_id,original_url,disposition,reason)
 values(keep_id,'Office for National Statistics','monthly_gdp','2026-10',0,keep_id,'https://www.ons.gov.uk/releases/gdpmonthlyestimateukoctober2026timeseries','canonical','Retain report with verified bulletin SHA-256'),
 (duplicate_id,'Office for National Statistics','monthly_gdp','2026-10',0,keep_id,'https://www.ons.gov.uk/releases/gdpmonthlyestimateukoctober2026','duplicate','Same release date, reference period, source bulletin and overlapping economic facts; archive, retain publication and correction evidence');
 update public.news_articles set status='archived',show_on_home=false,is_featured=false,noindex=true,needs_review_reason='Reconciled duplicate of canonical October 2026 ONS monthly GDP reporting; original publication retained in archive.' where id=duplicate_id;
end $reconcile$;
commit;