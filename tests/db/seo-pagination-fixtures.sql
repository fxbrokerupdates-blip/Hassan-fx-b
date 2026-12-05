-- Disposable SEO-only acceptance rows; not published to any hosted database.
insert into public.news_articles(slug,title,news_type,status,published_at,noindex,is_sample,canonical_url)
select 'seo-pagination-'||lpad(i::text,4,'0'),'Isolated pagination fixture '||i,'trading','published',now()-interval '5 days',false,false,null from generate_series(1,1101) i;
