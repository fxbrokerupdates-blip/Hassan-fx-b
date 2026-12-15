begin;
-- Explicitly park restricted feeds; rights to content do not override robots.
update fx_news_evidence.rapid_source_policies set enabled=false where endpoint in ('https://apps.bea.gov/rss/rss.xml','https://www.eia.gov/rss/press_rss.xml');
update fx_news_evidence.feed_policies set active=false where endpoint in ('https://apps.bea.gov/rss/rss.xml','https://www.eia.gov/rss/press_rss.xml');
-- Conservative 30-minute polling on previously successful RSS subscriptions; no sub-minute permission asserted.
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence) values
('https://www.bankofcanada.ca/content_type/press-releases/feed/','low',1800,'https://www.bankofcanada.ca/rss-feeds/ — official subscription; conservative 30-minute interval'),
('https://www.rba.gov.au/rss/rss-cb-media-releases.xml','low',1800,'https://www.rba.gov.au/qa/rss.html — official aggregator guidance; conservative 30-minute interval'),
('https://www.bls.gov/feed/cpi.rss','low',1800,'https://www.bls.gov/feed/ — official RSS; conservative 30-minute interval'),
('https://www.dol.gov/rss/releases.xml','low',1800,'https://www.dol.gov/rss — official RSS; conservative 30-minute interval')
on conflict(endpoint) do nothing;
update fx_news_evidence.edge_sources e set next_due=least(e.next_due,e.last_success+make_interval(secs=>t.interval_seconds)) from fx_news_evidence.polling_tiers t where t.endpoint=e.endpoint and t.enabled and e.approved and e.last_status='success' and e.failures=0 and (e.lease_until is null or e.lease_until<now());
-- Review the existing untested StatCan subject feeds together. Keep the already restricted endpoint disabled.
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern,upgrade_http,active)
select s.feed_url,'statcan.gc.ca','Statistics Canada','institution','Canada','https://www.statcan.gc.ca/en/sc/rss','https://www.statcan.gc.ca/en/terms-conditions/open-licence','Statistics Canada Open Licence: exact first-party titles only; mandatory product/date and as-is attribution, no endorsement. Editorial review remains required. No access when robots restrict or HTTP fails.','^https://www150[.]statcan[.]gc[.]ca/n1/daily-quotidien/[0-9]{6}/dq[0-9]{6}[a-z]-eng[.]htm$' ,null,false,true
from public.news_sources s join fx_news_evidence.source_reviews r on r.source_id=s.id where r.organization='Statistics Canada' and r.verification_status='discovered' and s.feed_url~'^https://www150[.]statcan[.]gc[.]ca/n1/rss/dai-quo/[0-9]{2}-eng[.]atom$'
on conflict(endpoint) do nothing;
update fx_news_evidence.source_reviews r set commercial_use_approved=true,rights_url=p.rights_url,rights_notes=p.rights_notes,directory_url=p.directory_url from public.news_sources s join fx_news_evidence.feed_policies p on p.endpoint=s.feed_url where r.source_id=s.id and r.organization='Statistics Canada' and r.verification_status='discovered' and p.active and p.organization='Statistics Canada';
commit;