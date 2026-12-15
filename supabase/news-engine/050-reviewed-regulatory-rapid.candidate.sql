begin;
-- Existing first-party verified public-domain release feeds only. Restrict the
-- rapid stream to regulatory policy announcements, not enforcement allegations.
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution)
select e.endpoint,r.organization,r.rights_url,
'^https://www[.]sec[.]gov/newsroom/press-releases/[0-9]{4}-[0-9]+-[a-z0-9-]+$',
'^SEC (Proposes Amendments to |Proposes Executive and Director Compensation Disclosure Reforms$|Issues Proposal to Restructure the Consolidated Audit Trail$|Publishes Guidance Regarding Proxy Voting Responsibilities for Investment Advisers$|Adopts Rules? |Adopts Amendments to )',
'^SEC Adopts','USD','regulatory','U.S. Securities and Exchange Commission'
from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id)
where e.endpoint='https://www.sec.gov/news/pressreleases.rss' and e.approved and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.sec.gov/about/webmaster-frequently-asked-questions'
on conflict(endpoint) do nothing;
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution)
select e.endpoint,r.organization,r.rights_url,
'^https://www[.]consumerfinance[.]gov/about-us/newsroom/[a-z0-9-]+/?$',
'^(CFPB Announces Finalization of Rule to |Agencies Announce Dollar Thresholds for )',
'^$','USD','regulatory','U.S. Consumer Financial Protection Bureau'
from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id)
where e.endpoint='https://www.consumerfinance.gov/about-us/newsroom/feed/' and e.approved and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.consumerfinance.gov/privacy/website-privacy-policy/'
on conflict(endpoint) do nothing;
-- Retain the publisher's original proposal/final-rule wording and exact link.
-- No article-body republication or promotion of enforcement allegations.
-- Never accelerate restricted or failed sources.
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence)
select e.endpoint,'low',1800,'Official CFPB RSS subscription; conservative 30-minute cadence; robots check required on every collection.'
from fx_news_evidence.edge_sources e where e.endpoint='https://www.consumerfinance.gov/about-us/newsroom/feed/' and e.approved and e.last_status='success'
on conflict(endpoint) do nothing;
update fx_news_evidence.edge_sources e set next_due=least(e.next_due,e.last_success+make_interval(secs=>t.interval_seconds))
from fx_news_evidence.polling_tiers t where e.endpoint=t.endpoint and e.endpoint='https://www.consumerfinance.gov/about-us/newsroom/feed/' and t.enabled and e.approved and e.last_status='success' and e.failures=0 and (e.lease_until is null or e.lease_until<now());
commit;