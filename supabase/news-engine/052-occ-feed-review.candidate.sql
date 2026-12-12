begin;
-- Two official OCC subscriptions, expressly listed by the publisher.
-- US government-authored factual titles only; all article bodies remain in editorial review.
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern,upgrade_http,active) values
('https://www.occ.gov/rss/occ_news.xml','occ.gov','Office of the Comptroller of the Currency','regulator','United States','https://www.occ.gov/rss/index-rss.html','https://www.usa.gov/government-copyright','Official federal regulator RSS explicitly offered for aggregation; government-authored title/link/date only, credit OCC. Exclude logos, third-party materials, enforcement allegations and article-body republication. Item-level review before publication.','^https://(www[.])?occ[.]gov/news-issuances/news-releases/[0-9]{4}/nr-occ-[0-9]{4}-[0-9]+[.]html$','^(OCC|Agencies|Federal Bank Regulatory Agencies).*(rule|capital|liquidity|risk|guidance|report|banking|lending|market|propos|regulation)',false,true),
('https://www.occ.gov/rss/occ_bulletins.xml','occ.gov','Office of the Comptroller of the Currency','regulator','United States','https://www.occ.gov/rss/index-rss.html','https://www.usa.gov/government-copyright','Official federal regulator RSS explicitly offered for aggregation; government-authored title/link/date only, credit OCC. Exclude logos, third-party materials and article-body republication. Item-level review before publication.','^https://(www[.])?occ[.]gov/news-issuances/bulletins/[0-9]{4}/bulletin-[0-9]{4}-[0-9]+[.]html$','capital|liquidity|risk|guidance|report|banking|lending|market|propos|regulation|rule',false,true)
on conflict(endpoint) do nothing;
-- Explicit source permission requirement: do not poll or approve BOJ commercial headlines.
update fx_news_evidence.organizations set rights_status='restricted',discovery_permitted=false where domain='boj.or.jp';
insert into fx_news_evidence.candidate_review_queue(domain,state,rights_url,aggregator_hits)
select domain,'restricted_review','https://www.boj.or.jp/en/about/copyright.htm',0 from fx_news_evidence.organizations where domain='boj.or.jp'
on conflict(domain) do update set state='restricted_review',rights_url=excluded.rights_url,checked_at=now();
-- Sierra Leone licence covers specified data/publication portals, not the generic site news feed.
update fx_news_evidence.candidate_review_queue set rights_url='https://www.statistics.sl/index.php/terms-and-conditions.html',checked_at=now() where domain='statistics.sl' and state='identity_feed_rights_review';
commit;