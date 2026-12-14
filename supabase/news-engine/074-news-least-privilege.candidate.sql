-- Candidate security correction; apply after prerequisite News schema and backup gate.
begin;
revoke insert,update,delete,truncate,references,trigger on public.news_articles,public.news_article_tags,public.news_categories,public.news_tags from anon;
revoke all privileges on public.news_sources,public.news_source_runs,public.news_source_errors,public.newsletter_campaigns,public.newsletter_subscribers from anon;
revoke truncate,references,trigger on public.news_articles,public.news_article_tags,public.news_categories,public.news_tags,public.news_sources,public.newsletter_campaigns,public.newsletter_subscribers from authenticated;
revoke insert,update,delete,truncate,references,trigger on public.news_source_runs,public.news_source_errors from authenticated;
alter policy news_read on public.news_articles using ((not is_sample and status='published' and published_at<=now()) or (select public.has_permission('news.view')));
-- Preserve launch_news_nonsample restrictive defense in depth.
alter policy news_article_tags_read on public.news_article_tags using (exists (select 1 from public.news_articles a where a.id=article_id));
commit;
