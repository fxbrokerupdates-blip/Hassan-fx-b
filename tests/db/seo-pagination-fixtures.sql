-- Disposable SEO-only acceptance rows; not published to any hosted database.
insert into public.news_articles(slug,title,news_type,status,published_at,noindex,is_sample,canonical_url)
select 'seo-pagination-'||lpad(i::text,4,'0'),'Isolated pagination fixture '||i,'trading','published',now()-interval '5 days',false,false,null from generate_series(1,1101) i;
-- Recent rows cover the News sitemap cap and canonical filtering before the cap.
insert into public.news_articles(slug,title,news_type,status,published_at,noindex,is_sample,canonical_url)
select 'seo-recent-page-'||lpad(i::text,4,'0'),'Isolated recent pagination fixture '||i,'trading','published',now()-interval '2 hours'-(i||' seconds')::interval,false,false,null from generate_series(1,1101) i;
insert into public.news_articles(slug,title,news_type,status,published_at,noindex,is_sample,canonical_url)
select 'seo-recent-external-'||lpad(i::text,4,'0'),'Isolated external canonical '||i,'trading','published',now()-interval '1 minute',false,false,'https://example.invalid/external/'||i from generate_series(1,250) i;
