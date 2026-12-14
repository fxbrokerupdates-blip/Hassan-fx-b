begin;
-- Official alternate distribution feed, not an attempt to bypass an access restriction.
-- Beehive's existing general feed returned HTTP 200 but an invalid content type.
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country)
select domain,'https://www.beehive.govt.nz/taxonomy/term/6830/feed',publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country
from fx_news_evidence.rights_manifest where domain='beehive.govt.nz' and endpoint='https://www.beehive.govt.nz/rss.xml' and decision='approved_scoped'
and not exists(select 1 from fx_news_evidence.candidate_probes p where p.domain='beehive.govt.nz' and p.state='restricted')
on conflict(domain,endpoint) do nothing;
insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
values('govinfo.gov','US Government Publishing Office (GovInfo)','https://www.govinfo.gov/','institution','US','https://www.govinfo.gov/feeds') on conflict(domain) do nothing;
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country)
values('govinfo.gov','https://www.govinfo.gov/rss/gaoreports.xml','US Government Publishing Office (GovInfo)','https://www.govinfo.gov/feeds','https://www.govinfo.gov/about/policies','US-GOV-17-USC-105','approved_scoped','Official first-party federal document metadata distributed by GPO; only private editorial review, no automatic republication.','Official listed RSS, existing HTTPS no-redirect robots checks and host cadence; not a substitute for restricted publisher routes.','Credit GPO GovInfo as distributor and GAO as issuing agency only when independently verified; link original.','Exclude copyrighted third-party works, logos, historical documents without valid publication dates, and unverified issuer identities. Count GPO only, not all issuing agencies.','private_review','^https://www[.]govinfo[.]gov/(app/details|content/pkg)/[A-Za-z0-9_./-]+$','econom|finance|financial|bank|trade|energy|oil|gas|inflation|budget|debt|investment|revenue|tax|mineral|export|import|market','US')
on conflict(domain,endpoint) do nothing;
commit;