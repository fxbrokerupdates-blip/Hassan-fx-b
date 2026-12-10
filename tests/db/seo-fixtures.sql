-- Isolated pre-build data for actual cached sitemap route acceptance, never production.
insert into public.news_articles(slug,title,news_type,status,published_at,noindex,is_sample,canonical_url,featured_image_url)
values
 ('seo-index-fixture','SEO & index fixture','trading','published',now()-interval '1 hour',false,false,null,'/images/logo.png'),
 ('seo-older-fixture','Older SEO fixture','trading','published',now()-interval '3 days',false,false,null,null),
 ('seo-draft-fixture','Draft SEO fixture','trading','draft',null,false,false,null,null),
 ('seo-noindex-fixture','Noindex SEO fixture','trading','published',now()-interval '1 hour',true,false,null,null),
 ('seo-sample-fixture','Sample SEO fixture','trading','published',now()-interval '1 hour',false,true,null,null),
 ('seo-canonical-fixture','Canonical SEO fixture','trading','published',now()-interval '1 hour',false,false,'https://example.invalid/original',null),
 ('seo-future-fixture','Future SEO fixture','trading','published',now()+interval '1 day',false,false,null,null);
