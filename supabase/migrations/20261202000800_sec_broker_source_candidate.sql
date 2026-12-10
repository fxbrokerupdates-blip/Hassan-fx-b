-- Candidate only. SEC provides public submission metadata under fair-access rules.
-- Do not enable until an actual operator contact and exact active broker mapping
-- have been confirmed; no live requests or automatic publication in this migration.
begin;
insert into public.news_sources(name,website_url,feed_url,source_type,news_type,broker_id,refresh_minutes,enabled,trusted,auto_publish,collection_permitted)
select 'SEC EDGAR — Interactive Brokers Group filings (activation pending)',
 'https://www.sec.gov/edgar/browse/?CIK=1381197',
 'https://data.sec.gov/submissions/CIK0001381197.json','institution','broker',b.id,60,false,true,false,false
from public.brokers b
where b.slug='interactive-brokers' and lower(trim(b.name))='interactive brokers' and b.status='active' and not b.is_sample
and not exists(select 1 from public.news_sources where feed_url='https://data.sec.gov/submissions/CIK0001381197.json');
commit;
