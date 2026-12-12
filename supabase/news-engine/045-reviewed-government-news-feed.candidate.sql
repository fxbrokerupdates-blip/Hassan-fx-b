begin;
insert into fx_news_evidence.feed_policies(endpoint,domain,organization,category,country,directory_url,rights_url,rights_notes,article_pattern,title_pattern,upgrade_http,active)
select 'https://www.sanews.gov.za/rss-old.xml','sanews.gov.za','South African Government News Agency','government','South Africa','https://www.sanews.gov.za/','https://www.sanews.gov.za/content/user-policy','Official media reuse permission with SAnews.gov.za credit; editorial review of factual market relevance, no automatic publication or third-party material.','^https://www[.]sanews[.]gov[.]za/(south-africa|business|world)/[a-z0-9-]+/?$','econom(y|ic)|inflation|interest rate|budget|treasury|trade|energy|oil|gold|mining|currency|rand|investment',false,true
where exists(select 1 from fx_news_evidence.candidate_probes where domain='sanews.gov.za' and state='feed_review' and feed_urls::jsonb ? 'https://www.sanews.gov.za/rss-old.xml')
on conflict(endpoint) do nothing;
commit;