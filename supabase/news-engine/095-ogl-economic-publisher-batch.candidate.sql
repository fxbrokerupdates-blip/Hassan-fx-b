begin;
-- Reviewed GOV.UK first-party publisher group. Same established OGL and Content API identity gates.
with v(slug,publisher,title_pattern) as(values
('intellectual-property-office','Intellectual Property Office','patent|intellectual property|designs system|innovation|investment|trade mark'),
('regulatory-policy-committee','Regulatory Policy Committee','regulation|regulatory|impact assessment|competition|energy independence|business burdens'),
('low-pay-commission','Low Pay Commission','minimum wage|living wage|pay|earnings|employment'),
('wales-office','Wales Office','steel|investment|jobs|trade|energy|economic growth|infrastructure|manufacturing'),
('scotland-office','Scotland Office','investment|jobs|trade|energy|economic growth|infrastructure|manufacturing'),
('marine-management-organisation','Marine Management Organisation','fishing effort|landings statistics|fisheries statistics|fishing industry|economic growth|offshore energy'),
('uk-research-and-innovation','UK Research and Innovation','investment|funding|economic growth|innovation|industrial|research financing'))
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country)
select 'gov.uk','https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D='||v.slug,v.publisher,'https://www.gov.uk/government/organisations/'||v.slug,'https://www.gov.uk/help/reuse-govuk-content','OGL-3.0','approved_scoped','First-party GOV.UK announcement metadata only; item-level OGL verification and exact primary publisher identity required before original reporting.','Official filtered Atom, original Content API, HTTPS only, no redirects, robots and existing host leases/budgets. No external publisher domain.','Credit exact primary issuing body, GOV.UK and OGL v3.0; disclose modifications.','Exclude separately licensed or third-party material, logos, personal data, and any co-tag-only identity; no automatic publication.','private_review','^https://www[.]gov[.]uk/government/news/[a-z0-9-]+$',v.title_pattern,'GB'
from v join fx_news_evidence.organizations o on o.domain='gov.uk' where o.rights_status<>'restricted' on conflict(domain,endpoint) do nothing;
commit;