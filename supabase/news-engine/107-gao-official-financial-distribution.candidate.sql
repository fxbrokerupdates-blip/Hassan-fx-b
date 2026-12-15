begin;
insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
values('gao.gov','US Government Accountability Office','https://www.gao.gov/','institution','US','https://www.gao.gov/about/stay-connected')
on conflict(domain) do nothing;
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country)
select 'gao.gov',v.endpoint,'US Government Accountability Office','https://www.gao.gov/about/stay-connected','https://www.gao.gov/copyright','US-GOV-17-USC-105','approved_scoped',
'Official GAO government-work release metadata for private review only; source terms permit copying and distribution of GAO works.',
'Exact official listed HTTPS feed; respect robots, host lease, existing cadence, and no redirects.',
'Attribute GAO and link to the original report; no implication of endorsement.',
'Exclude third-party copyrighted content, logos, personal information and unverified issuer or publication dates; no automatic public reproduction.',
'private_review','^https://www[.]gao[.]gov/products/[A-Za-z0-9-]+/?$','econom|finance|financial|bank|trade|energy|inflation|budget|debt|investment|tax|market|credit|regulat|employ','US'
from (values('https://www.gao.gov/rss/topic/Financial_Markets_and_Institutions'),('https://www.gao.gov/rss/topic/Economic_Development')) v(endpoint)
where not exists(select 1 from fx_news_evidence.candidate_probes p where p.domain='gao.gov' and p.state='restricted')
and not exists(select 1 from fx_news_evidence.edge_sources e where e.host='www.gao.gov' and e.last_status='robots_restricted')
on conflict(domain,endpoint) do nothing;
commit;