-- Disposable isolated stack only; never load in hosted projects.
-- Keep original is_sample=true rows to test exclusion.
insert into public.banner_prompts(title,prompt_text,category,aspect_ratio,language,status,published_at,publish_date,access_level,is_sample,preview_image_url)
select 'Isolated acceptance prompt '||i,'Disposable UI fixture text '||i,'gold','1:1','en','published',now()-i*interval '1 minute',(now() at time zone 'utc')::date,case when i=1 then 'public' else 'members' end,false,'/images/banner-prompt.png' from generate_series(1,4) i;
insert into public.video_scripts(title,topic,hook,body,closing,cta,duration_seconds,language,status,published_at,publish_date,access_level,is_sample)
select 'Isolated acceptance script '||i,'Disposable topic','Disposable hook','Disposable script','Disposable closing','Disposable CTA',(array[40,60,90])[i],'en','published',now()-i*interval '1 minute',(now() at time zone 'utc')::date,case when i=1 then 'public' else 'members' end,false from generate_series(1,3) i;
insert into public.news_articles(slug,title,news_type,status,published_at,category_id,summary,content,is_sample,noindex)
select 'launch-isolated-article','Isolated acceptance article','broker','published',now()-interval '2 minutes',id,'Disposable isolated content','Disposable isolated content used exclusively in browser acceptance.',false,true from news_categories where slug='broker-news';
