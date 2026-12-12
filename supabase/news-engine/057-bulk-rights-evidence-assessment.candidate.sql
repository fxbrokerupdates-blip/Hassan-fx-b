begin;
-- Verified publisher/endpoint rights manifest; never infer permission from
-- domain suffix, a public RSS URL, a generic license link or a keyword.
create table fx_news_evidence.rights_manifest(
 domain text not null references fx_news_evidence.organizations(domain),
 endpoint text not null,
 publisher text not null,
 directory_url text not null,
 policy_url text not null,
 license_id text not null,
 decision text not null check(decision in ('approved_scoped','restricted','review_required')),
 commercial_scope text not null,
 access_restrictions text not null,
 attribution text not null,
 exclusions text not null,
 publication_format text not null check(publication_format in ('private_review','none')),
 article_pattern text,
 title_pattern text,
 country text,
 reviewed_at timestamptz not null default now(),
 primary key(domain,endpoint),
 check(endpoint ~ '^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$'),
 check(lower(regexp_replace(split_part(endpoint,'/',3),'^www[.]',''))=domain),
 check(policy_url ~ '^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$'),
 check(lower(regexp_replace(split_part(policy_url,'/',3),'^www[.]',''))=domain),
 check(directory_url ~ '^https://[A-Za-z0-9.-]+/[^[:space:]<>@]*$'),
 check(lower(regexp_replace(split_part(directory_url,'/',3),'^www[.]',''))=domain),
 check(decision<>'approved_scoped' or (article_pattern is not null and publication_format='private_review' and length(commercial_scope)>20 and length(attribution)>10 and length(exclusions)>10))
);
alter table fx_news_evidence.rights_manifest enable row level security;
revoke all on fx_news_evidence.rights_manifest from public,anon,authenticated,service_role;

-- Explicit decisions from publisher documentation, not keyword-generated
-- permission. Approved collection is private until item-level conditions
-- and public attribution can be satisfied.
insert into fx_news_evidence.rights_manifest(domain,endpoint,publisher,directory_url,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,article_pattern,title_pattern,country) values
('ssb.no','https://www.ssb.no/en/rss/','Statistics Norway (SSB)','https://www.ssb.no/en/diverse/rss','https://www.ssb.no/en/diverse/lisens','CC-BY-4.0','approved_scoped','SSB-owned official economic statistical releases may be commercially shared and adapted under CC BY 4.0.','Robots and access check at collection; no redirects or bypass.','Credit Statistics Norway; link CC BY 4.0 and indicate changes. No endorsement.','Exclude confidential/personal data, photographs, banknote images and third-party material.','private_review','^https://www[.]ssb[.]no/en/(arbeid-og-lonn|priser-og-prisindekser|nasjonalregnskap-og-konjunkturer|utenriksokonomi|bank-og-finansmarked|energi-og-industri|virksomheter-foretak-og-regnskap)/[a-z0-9/-]+/?$','inflation|price|employment|unemployment|wages|trade|interest|credit|GDP|production|econom|retail','NO'),
('cnb.cz','https://www.cnb.cz/en/.content/rss-feed/rss-feed_tz.xml','Czech National Bank','https://www.cnb.cz/en/general/rss/','https://www.cnb.cz/en/privacy-statement-and-disclaimer/disclaimer-copyright/','CNB-website-terms','approved_scoped','Official CNB institutional press releases may be stored and reproduced; preserve original facts and meaning.','Robots and access check; no redirects or bypass.','Source: the CNB. Original link opens separately. No alteration of original material.','Exclude individually authored texts, third-party works, logos, images and banknote material.','private_review','^https://www[.]cnb[.]cz/en/cnb-news/press-releases/[A-Za-z0-9_-]+/?$','monetary|interest|inflation|financial stability|foreign exchange|bank board|policy rate|financial market','CZ'),
('centralbank.ie','https://www.centralbank.ie/feeds/news-media-feed','Central Bank of Ireland','https://www.centralbank.ie/fns/rss-feeds','https://www.centralbank.ie/fns/re-use-of-public-sector-information','CBI-public-sector-information','approved_scoped','First-party public-sector financial releases reusable under the Bank PSI licence; individual release review required.','Robots and access check; no redirects or bypass.','Credit Central Bank of Ireland, link PSI policy and original source; identify changes.','Exclude third-party rights, logos, personal data, enforcement allegations and unverified quotations.','private_review','^https://www[.]centralbank[.]ie/news/article/[a-zA-Z0-9-]+/?$','monetary|interest|inflation|financial stability|economic|credit|mortgage|financial market|banking|statistic','IE'),
('centralbank.ie','https://www.centralbank.ie/feeds/markets-updates-feed','Central Bank of Ireland','https://www.centralbank.ie/fns/rss-feeds','https://www.centralbank.ie/fns/re-use-of-public-sector-information','CBI-public-sector-information','approved_scoped','First-party public-sector financial releases reusable under the Bank PSI licence; individual release review required.','Robots and access check; no redirects or bypass.','Credit Central Bank of Ireland, link PSI policy and original source; identify changes.','Exclude third-party rights, logos, personal data and enforcement allegations.','private_review','^https://www[.]centralbank[.]ie/(news/article|regulation/markets-update)/[a-zA-Z0-9/-]+/?$','market|regulation|financial|securities|investment','IE'),
('bls.gov','https://www.bls.gov/feed/bls_latest.rss','US Bureau of Labor Statistics','https://www.bls.gov/help/hlp_rss.htm','https://www.bls.gov/opub/copyright-information.htm','US-federal-public-domain','approved_scoped','BLS first-party federal statistical text is public domain. Only official economic release pages.','Robots and access check; no redirects or bypass.','Credit US Bureau of Labor Statistics and original link.','Exclude photographs, illustrations, trademark and non-BLS content.','private_review','^https://www[.]bls[.]gov/news[.]release/[a-zA-Z0-9_.-]+[.]htm$','employment|unemployment|price|productivity|earnings|compensation|labor|labour|wage','US'),
('boj.or.jp','https://www.boj.or.jp/en/rss/whatsnew.xml','Bank of Japan','https://www.boj.or.jp/en/','https://www.boj.or.jp/en/about/copyright.htm','BOJ-website-terms','restricted','Commercial copying or reproduction requires prior permission.','Do not collect or publish commercially without permission.','Bank of Japan credit required.','Graphics and separately restricted material excluded.','none',null,null,'JP'),
('bnm.md','https://www.bnm.md/ro/rss.xml','National Bank of Moldova','https://www.bnm.md/','https://www.bnm.md/en/content/terms-use','NBM-website-terms','review_required','Personal-copy clause and conditional redistribution provisions require scope clarification.','No automated collection approval inferred.','Credit NBM; paid documents require free-source notices.','Do not use third-party or separately restricted content.','none',null,null,'MD'),
('statistics.sl','https://www.statistics.sl/index.php?format=feed&type=rss','Statistics Sierra Leone','https://www.statistics.sl/','https://www.statistics.sl/index.php/open-license-agreement.html','StatsSL-open-license','review_required','Commercial reuse allowed for covered statistical data, but generic website feed scope not established by the enumerated covered portals.','Do not activate generic RSS until scope and access verified.','Publisher-specific license notice and link required; adapted material separately identified.','Exclude third-party data, software and logos.','none',null,null,'SL'),
('statistics.sl','https://www.statistics.sl/index.php?format=feed&type=atom','Statistics Sierra Leone','https://www.statistics.sl/','https://www.statistics.sl/index.php/open-license-agreement.html','StatsSL-open-license','review_required','Commercial reuse allowed for covered statistical data, but generic website feed scope not established by the enumerated covered portals.','Do not activate generic Atom until scope and access verified.','Publisher-specific license notice and link required; adapted material separately identified.','Exclude third-party data, software and logos.','none',null,null,'SL'),
('apublica.org','https://apublica.org/feed/','Agência Pública','https://apublica.org/quem-somos/','https://apublica.org/republish-our-stories/','CC-BY-ND','review_required','No-derivatives republication terms and item-specific licenses require author and article review; some materials use NC-ND.','Do not infer permission for excerpts, translations or generic feed.','Prominent author and publisher credits plus original article link.','Exclude NC and third-party materials; retain text intact where permitted.','none',null,null,'BR')
on conflict(domain,endpoint) do nothing;

-- One state per existing organization, including organizations without a feed.
-- Fingerprint changes cause a reassessment; unchanged rows are not reprocessed.
create table fx_news_evidence.rights_assessments(
 domain text primary key references fx_news_evidence.organizations(domain),
 state text not null check(state in ('approved_scoped','restricted','policy_scope_review','policy_page_review','policy_missing','endpoint_missing','inspection_pending','inspection_restricted')),
 policy_urls jsonb not null default '[]',
 endpoint_count int not null default 0,
 manifest_count int not null default 0,
 evidence_fingerprint text not null,
 assessed_at timestamptz not null default now()
);
alter table fx_news_evidence.rights_assessments enable row level security;
revoke all on fx_news_evidence.rights_assessments from public,anon,authenticated,service_role;
create or replace function fx_news_evidence.assess_rights_batch(p_limit int default 1000) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb; registered int:=0;
begin
 if not pg_try_advisory_xact_lock(820005057) then return '{"status":"busy"}';end if;
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '{"status":"paused"}';end if;
 with inventory as materialized(
 select o.domain,o.category,o.rights_status,p.state probe_state,coalesce(p.feed_urls,'[]') feeds,coalesce(p.policy_urls,'[]') policies,
 coalesce(m.approved,0) approved,coalesce(m.restricted,0) restricted,coalesce(m.n,0) n,
 encode(sha256(convert_to(jsonb_build_array(o.organization,o.rights_status,p.state,p.feed_urls,p.policy_urls,m.signature)::text,'UTF8')),'hex') fp
 from fx_news_evidence.organizations o left join fx_news_evidence.candidate_probes p using(domain)
 left join lateral (select count(*) n,count(*) filter(where decision='approved_scoped') approved,count(*) filter(where decision='restricted') restricted,
 jsonb_agg(to_jsonb(r) order by endpoint) signature from fx_news_evidence.rights_manifest r where r.domain=o.domain) m on true
 ), due as(
 select i.* from inventory i left join fx_news_evidence.rights_assessments a using(domain)
 where a.domain is null or a.evidence_fingerprint<>i.fp
 order by case when i.n>0 then 0 when i.probe_state='feed_review' then 1 when i.category in ('central_bank','government','regulator') then 2 else 3 end,i.domain
 limit greatest(1,least(1000,coalesce(p_limit,1000)))
 ), changes as(
 insert into fx_news_evidence.rights_assessments(domain,state,policy_urls,endpoint_count,manifest_count,evidence_fingerprint)
 select domain,case when rights_status='restricted' or restricted>0 then 'restricted'
 when probe_state='restricted' then 'inspection_restricted'
 when approved>0 then 'approved_scoped' when n>0 then 'policy_scope_review'
 when probe_state='feed_review' and jsonb_array_length(policies)>0 then 'policy_page_review'
 when probe_state='feed_review' then 'policy_missing' when probe_state='no_feed' then 'endpoint_missing'
 else 'inspection_pending' end,policies,jsonb_array_length(feeds),n,fp from due
 on conflict(domain) do update set state=excluded.state,policy_urls=excluded.policy_urls,endpoint_count=excluded.endpoint_count,manifest_count=excluded.manifest_count,evidence_fingerprint=excluded.evidence_fingerprint,assessed_at=now() returning state
 )
 select coalesce(jsonb_object_agg(state,n),'{}') into result from (select state,count(*) n from changes group by state) s;
 -- Only reviewed, scoped entries matched to the existing inventory; do not
 -- overwrite an existing policy or revive restricted endpoints.
 insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern)
 select m.endpoint,m.domain,m.publisher,o.category,m.country,m.directory_url,m.policy_url,
 concat_ws(' | ',m.license_id,m.commercial_scope,m.access_restrictions,m.attribution,m.exclusions,'Private editorial review only.'),
 m.article_pattern,m.title_pattern
 from fx_news_evidence.rights_manifest m join fx_news_evidence.rights_assessments a using(domain)
 join fx_news_evidence.organizations o using(domain)
 where m.decision='approved_scoped' and a.state='approved_scoped' and m.reviewed_at>now()-interval '90 days'
 and o.rights_status<>'restricted' and o.category in ('central_bank','government','regulator','institution')
 and not exists(select 1 from fx_news_evidence.candidate_probes p where p.domain=m.domain and p.state='restricted')
 and not exists(select 1 from public.news_sources ns join fx_news_evidence.source_reviews r on r.source_id=ns.id where ns.feed_url=m.endpoint and (not r.commercial_use_approved or r.verification_status in ('restricted','requires_permission')))
 on conflict(endpoint) do nothing;
 get diagnostics registered=row_count;
 return jsonb_build_object('assessed',result,'new_eligible_policies',registered);
end $fn$;
revoke all on function fx_news_evidence.assess_rights_batch(int) from public,anon,authenticated,service_role;
-- Keep scheduler independent of chat; use existing registration function.
select cron.schedule('fx-news-rights-assessment','5,20,35,50 * * * *','select fx_news_evidence.assess_rights_batch(1000)') where not exists(select 1 from cron.job where jobname='fx-news-rights-assessment');
commit;
