-- Additive, fail-closed source evidence. Never enable or publish on discovery alone.
create schema if not exists fx_news_evidence;
revoke all on schema fx_news_evidence from public, anon, authenticated;
create table if not exists fx_news_evidence.source_reviews (
 source_id uuid primary key references public.news_sources(id) on delete cascade,
 organization text not null,
 directory_url text not null check(directory_url like 'https://%'),
 rights_url text,
 rights_notes text not null,
 discovery_at timestamptz not null default now(),
 verification_status text not null default 'discovered' check(verification_status in ('discovered','verified','restricted','requires_permission','unavailable')),
 connection_checked_at timestamptz,
 valid_items integer check(valid_items >= 0),
 commercial_use_approved boolean not null default false,
 check(verification_status <> 'verified' or (connection_checked_at is not null and valid_items > 0))
);
alter table fx_news_evidence.source_reviews enable row level security;
revoke all on fx_news_evidence.source_reviews from public, anon, authenticated;
with candidates(name,website_url,feed_url,country,source_type,organization,rights_url,rights_notes) as (
 values
('BEA — Economic releases','https://www.bea.gov/resources/for-developers','https://apps.bea.gov/rss/rss.xml','US','institution','BEA','https://www.bea.gov/help/faq/147','Public-domain except where stated; source-level restrictions still require review.'),
('EIA — Today in Energy','https://www.eia.gov/tools/rssfeeds/','https://www.eia.gov/rss/todayinenergy.xml','US','institution','EIA','https://www.eia.gov/about/copyrights_reuse.php','Attribution required; exclude third-party materials.'),
('EIA — Press releases','https://www.eia.gov/tools/rssfeeds/','https://www.eia.gov/rss/press_rss.xml','US','institution','EIA','https://www.eia.gov/about/copyrights_reuse.php','Attribution required; exclude third-party materials.'),
('US Census Bureau — Economic indicators','https://www.census.gov/about/contact-us/feeds.html','https://www.census.gov/economic-indicators/indicator.xml','US','institution','US Census Bureau',null,'Rights review pending.'),
('Statistics Canada — Economic accounts','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/36-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Statistics Canada — International trade','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/12-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Statistics Canada — Labour','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/14-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Statistics Canada — Prices and price indexes','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/18-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Statistics Canada — Retail and wholesale','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/20-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Statistics Canada — Energy','https://www.statcan.gc.ca/en/sc/rss','https://www150.statcan.gc.ca/n1/rss/dai-quo/25-eng.atom','CA','institution','Statistics Canada',null,'Rights review pending.'),
('Swiss National Bank — Monetary policy','https://www.snb.ch/en/services-events/digital-services/rss-calendar-feeds','https://www.snb.ch/public/rss/en/mopo','CH','central_bank','Swiss National Bank',null,'RSS 1.0; rights and parser compatibility pending.'),
('Swiss National Bank — Press releases','https://www.snb.ch/en/services-events/digital-services/rss-calendar-feeds','https://www.snb.ch/public/rss/en/pressrel','CH','central_bank','Swiss National Bank',null,'RSS 1.0; rights and parser compatibility pending.')
), inserted as (
 insert into public.news_sources(name,website_url,feed_url,country,source_type,news_type,enabled,trusted,auto_publish,collection_permitted,refresh_minutes,priority)
 select name,website_url,feed_url,country,source_type,'trading',false,false,false,false,30,60 from candidates c
 where not exists(select 1 from public.news_sources s where s.feed_url=c.feed_url)
 returning id,feed_url
), all_sources as (
 select id,feed_url from inserted
 union all
 select s.id,s.feed_url from public.news_sources s join candidates c on c.feed_url=s.feed_url
)
insert into fx_news_evidence.source_reviews(source_id,organization,directory_url,rights_url,rights_notes)
select distinct on (s.id) s.id,c.organization,c.website_url,c.rights_url,c.rights_notes
from all_sources s join candidates c using(feed_url)
on conflict(source_id) do nothing;
