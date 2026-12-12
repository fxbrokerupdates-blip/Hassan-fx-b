begin;
-- Promote only verified first-party central bank notices, not staff opinion,
-- third-party reports, allegations or unverified market interpretations.
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution)
select e.endpoint,r.organization,r.rights_url,
'^https://www[.]riksbank[.]se/en-gb/press-and-published/notices-and-press-releases/notices/[0-9]{4}/[a-z0-9-]+/?$',
'^(The Riksbank.s Financial Markets Survey:|New regulations to safeguard payments)',
'^$','SEK','central_banks','Sveriges Riksbank'
from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id)
where e.endpoint='https://www.riksbank.se/en-gb/rss/notices/' and e.approved
and r.commercial_use_approved and r.verification_status='verified' and e.last_status='success' and e.valid_items>0
and r.rights_url='https://www.riksbank.se/en-gb/about-the-riksbank/about-the-website/open-data--information-available-for-re-use/'
on conflict(endpoint) do nothing;
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence)
select e.endpoint,'low',1800,'Official publisher RSS subscription directory; conservative 30-minute cadence; robots and access checked on each collection.'
from fx_news_evidence.edge_sources e join fx_news_evidence.rapid_source_policies p using(endpoint)
where e.endpoint='https://www.riksbank.se/en-gb/rss/notices/' and e.approved and e.last_status='success' and p.enabled
on conflict(endpoint) do nothing;
update fx_news_evidence.edge_sources e set next_due=least(e.next_due,e.last_success+make_interval(secs=>t.interval_seconds))
from fx_news_evidence.polling_tiers t where e.endpoint=t.endpoint and e.endpoint='https://www.riksbank.se/en-gb/rss/notices/'
and t.enabled and e.approved and e.last_status='success' and e.failures=0 and (e.lease_until is null or e.lease_until<now());
commit;
