begin;
-- Existing inspected candidate: official Swedish central bank RSS directory.
-- Reuse is limited to Riksbank-owned financial material; third-party material
-- and graphics are excluded. All collected items remain editorial-review only.
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern)
select v.endpoint,'riksbank.se','Sveriges Riksbank','central_bank','SE',
'https://www.riksbank.se/en-gb/press-and-published/subscribe-via-rss/',
'https://www.riksbank.se/en-gb/about-the-riksbank/about-the-website/open-data--information-available-for-re-use/',
'First-party central bank decisions and financial notices only. Credit Sveriges Riksbank and date; no endorsement, third-party material, logos or graphics. Item-level review before publication.',
v.article_pattern,v.title_pattern
from (values
 ('https://www.riksbank.se/en-gb/rss/notices/','^https://www[.]riksbank[.]se/en-gb/press-and-published/notices-and-press-releases/notices/[0-9]{4}/[a-z0-9-]+/?$','monetary policy|financial market|financial stability|policy rate|banks. lending|interest rate|exchange rate|payments|currency|inflation|foreign exchange'),
 ('https://www.riksbank.se/en-gb/rss/minutes-of-the-executive-boards-monetary-policy-meetings/','^https://www[.]riksbank[.]se/en-gb/press-and-published/notices-and-press-releases/press-releases/[0-9]{4}/[a-z0-9-]+/?$','^Minutes of the monetary policy meeting')
) v(endpoint,article_pattern,title_pattern)
where exists(select 1 from fx_news_evidence.candidate_probes p where p.domain='riksbank.se' and p.state='feed_review' and p.feed_urls ? v.endpoint)
on conflict(endpoint) do nothing;

-- Distinguish technical failure from rights review and never count a mere
-- policy registration as successful collection.
create or replace view fx_news_evidence.bulk_feed_review_candidates with (security_invoker=true) as
select p.domain,o.organization,o.category,o.country,u.endpoint,p.checked_at,p.policy_urls,
case when o.rights_status='restricted' or r.verification_status in ('restricted','requires_permission') or r.commercial_use_approved=false then 'restricted'
when e.approved and r.commercial_use_approved and r.verification_status='verified' and e.last_success is not null then 'collecting'
when e.approved and r.commercial_use_approved and e.last_status is not null and e.last_status<>'success' then 'collection_failed'
when e.approved and r.commercial_use_approved then 'collection_pending'
when fp.active and fp.domain=p.domain and coalesce(r.commercial_use_approved,true) then 'reviewed_policy'
when jsonb_array_length(p.policy_urls)>0 then 'rights_review'
else 'rights_evidence_missing' end as stage,
case when o.category in ('central_bank','government','regulator') then 0 when o.category in ('exchange','institution') then 1 else 2 end as priority
from fx_news_evidence.candidate_probes p join fx_news_evidence.organizations o using(domain)
cross join lateral (select distinct value as endpoint from jsonb_array_elements_text(p.feed_urls) where value !~* '(/comments(/|$)|[?&]feed=comments|/podcast(/|$))') u
left join fx_news_evidence.feed_policies fp on fp.endpoint=u.endpoint
left join fx_news_evidence.edge_sources e on e.endpoint=u.endpoint
left join lateral (select sr.verification_status,sr.commercial_use_approved from public.news_sources ns join fx_news_evidence.source_reviews sr on sr.source_id=ns.id where ns.feed_url=u.endpoint order by (sr.verification_status in ('restricted','requires_permission') or not sr.commercial_use_approved) desc,sr.source_id limit 1) r on true
where p.state='feed_review';
revoke all on fx_news_evidence.bulk_feed_review_candidates from public,anon,authenticated,service_role;
commit;
