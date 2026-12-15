begin;
-- The distribution endpoint must still belong to its registered domain.
-- Exact, administrator-reviewed exceptions ONLY for the linked directory/licence.
create table if not exists fx_news_evidence.publisher_domain_authorizations(
 id uuid primary key default gen_random_uuid(),
 domain text not null references fx_news_evidence.organizations(domain),
 publisher text not null,
 endpoint text not null,
 directory_url text not null,
 policy_url text not null,
 license_id text not null,
 article_pattern text not null,
 title_pattern text not null,
 ownership_evidence text not null check(length(ownership_evidence)>50),
 authorized_scope text not null check(length(authorized_scope)>30),
 reviewed_at timestamptz not null default now(),
 unique(id,domain,publisher,endpoint,directory_url,policy_url,license_id,article_pattern,title_pattern),
 unique(domain,endpoint),
 check(lower(regexp_replace(split_part(endpoint,'/',3),'^www[.]',''))=domain),
 check(endpoint~'^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$' and directory_url~'^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$' and policy_url~'^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$')
);
alter table fx_news_evidence.publisher_domain_authorizations enable row level security;
revoke all on fx_news_evidence.publisher_domain_authorizations from public,anon,authenticated,service_role;
alter table fx_news_evidence.rights_manifest add column if not exists domain_authorization_id uuid;
alter table fx_news_evidence.rights_manifest drop constraint rights_manifest_check1,drop constraint rights_manifest_check2;
alter table fx_news_evidence.rights_manifest add constraint rights_manifest_exact_policy_domain check(lower(regexp_replace(split_part(policy_url,'/',3),'^www[.]',''))=domain or domain_authorization_id is not null),
 add constraint rights_manifest_exact_directory_domain check(lower(regexp_replace(split_part(directory_url,'/',3),'^www[.]',''))=domain or domain_authorization_id is not null),
 add constraint rights_manifest_cross_domain_scope check(domain_authorization_id is null or (article_pattern is not null and title_pattern is not null and publication_format='private_review')),
 add constraint rights_manifest_exact_authorization foreign key(domain_authorization_id,domain,publisher,endpoint,directory_url,policy_url,license_id,article_pattern,title_pattern) references fx_news_evidence.publisher_domain_authorizations(id,domain,publisher,endpoint,directory_url,policy_url,license_id,article_pattern,title_pattern);
-- The endpoint host constraint is unchanged. Existing collector host checks,
-- robots, cooldown, item review and rights-conflict checks remain unchanged.
insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url) values
('stat.gov.pl','Statistics Poland','https://stat.gov.pl/en/','government','PL','https://stat.gov.pl/en/rss/'),
('info.gov.hk','Hong Kong Information Services Department','https://www.info.gov.hk/gia/','government','HK','https://data.gov.hk/en-data/dataset/hk-isd-gnmis-gnmis/resource/751b5a45-5c70-4ccb-9aff-d18fdcf2750e') on conflict(domain) do nothing;
insert into fx_news_evidence.publisher_domain_authorizations(domain,publisher,endpoint,directory_url,policy_url,license_id,article_pattern,title_pattern,ownership_evidence,authorized_scope) values
('stat.gov.pl','Statistics Poland','https://stat.gov.pl/rss/en/3/3.xml','https://stat.gov.pl/en/rss/','https://bip.stat.gov.pl/en/contact-with-the-office/reuse-of-public-sector-information/','PL-2021-open-data-act','^https://stat[.]gov[.]pl/en/(topics|latest-statistical-news|news)/[a-zA-Z0-9_.,/-]+[.]html$','inflation|consumer price|GDP|gross domestic product|industrial production|employment|unemployment|wages|foreign trade|retail sales|producer price|economic growth|business tendency','Official RSS directory links this exact feed and the BIP subdomain; BIP identifies the same Statistics Poland office and links stat.gov.pl. Reuse of published public-sector information under 2021 Act; source, creation/acquisition and processing disclosures required.','First-party official statistical RSS titles and links only, private editorial review. Exclude restricted, third-party or personal content and separately licensed assets.'),
('info.gov.hk','Hong Kong Information Services Department','https://www.info.gov.hk/gia/rss/general_en.xml','https://data.gov.hk/en-data/dataset/hk-isd-gnmis-gnmis/resource/751b5a45-5c70-4ccb-9aff-d18fdcf2750e','https://data.gov.hk/en/terms-and-conditions','DATA-GOV-HK-1.2','^https://www[.]info[.]gov[.]hk/gia/general/[0-9]{6}/[0-9]{2}/P[0-9]+[.]htm$','inflation|consumer price|GDP|gross domestic product|employment|unemployment|external trade|exports|imports|monetary|financial stability|interest rate|foreign exchange|economic growth|retail sales','Official DATA.GOV.HK resource identifies Information Services Department as provider and the exact info.gov.hk RSS path. Terms v1.2 permit commercial reuse of listed Data, with attribution and ownership acknowledgement. HTTPS only; no insecure HTTP fallback.','Only exact listed RSS dataset metadata for private editorial review. No broader permission for linked article text; separate item-level rights review; exclude third-party and personal content.')
on conflict(domain,endpoint) do nothing;
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country,domain_authorization_id)
select domain,endpoint,publisher,directory_url,policy_url,license_id,'approved_scoped',authorized_scope,'Exact authorized HTTPS endpoint only; respect robots, HTTP failures and cooldown. No redirect bypass.','Credit the issuing government body, original URL, creation/acquisition date and processing; for HK also acknowledge HKSAR Government ownership and DATA.GOV.HK.','Exclude third-party content, separately licensed text, imagery, logos, personal data and uncertain facts; no automatic republication.','private_review',article_pattern,title_pattern,case domain when 'stat.gov.pl' then 'PL' else 'HK' end,id from fx_news_evidence.publisher_domain_authorizations where domain in ('stat.gov.pl','info.gov.hk')
on conflict(domain,endpoint) do nothing;
-- Regression: valid explicit tuple exists, unauthorized changes must fail.
do $test$
declare n int;
begin
 select count(*) into n from fx_news_evidence.rights_manifest where domain in ('stat.gov.pl','info.gov.hk') and domain_authorization_id is not null;
 if n<>2 then raise exception 'Expected exactly two explicit reviewed relationships';end if;
 begin
 update fx_news_evidence.rights_manifest set domain_authorization_id=null where domain='stat.gov.pl';raise exception 'Unauthorized missing authorization accepted';
 exception when check_violation then null;end;
 begin
 update fx_news_evidence.rights_manifest set policy_url='https://example.org/unrelated' where domain='stat.gov.pl';raise exception 'Unauthorized license accepted';
 exception when foreign_key_violation then null;end;
 begin
 update fx_news_evidence.rights_manifest set publisher='Unrelated publisher' where domain='info.gov.hk';raise exception 'Unauthorized publisher accepted';
 exception when foreign_key_violation then null;end;
 begin
 update fx_news_evidence.rights_manifest set endpoint='https://stat.gov.pl/rss/unreviewed.xml' where domain='stat.gov.pl';raise exception 'Unauthorized endpoint accepted';
 exception when foreign_key_violation then null;end;
 begin
 update fx_news_evidence.rights_manifest set article_pattern='.*' where domain='info.gov.hk';raise exception 'Unauthorized scope accepted';
 exception when foreign_key_violation then null;end;
end $test$;
commit;