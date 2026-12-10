-- Isolated release candidate. Preserve all records and staff management.
-- Not authorization to run on production. Idempotent policy replacement.
begin;
drop policy if exists launch_brokers_nonsample on public.brokers;
create policy launch_brokers_nonsample on public.brokers as restrictive for select to anon,authenticated using(not is_sample or public.has_permission('brokers.manage'));
drop policy if exists launch_news_nonsample on public.news_articles;
create policy launch_news_nonsample on public.news_articles as restrictive for select to anon,authenticated using((not is_sample and status='published' and published_at<=now()) or public.has_permission('news.view'));
drop policy if exists launch_prompts_nonsample on public.banner_prompts;
create policy launch_prompts_nonsample on public.banner_prompts as restrictive for select to anon,authenticated using((not is_sample and status='published' and published_at<=now()) or public.has_permission('prompts.manage'));
drop policy if exists launch_scripts_nonsample on public.video_scripts;
create policy launch_scripts_nonsample on public.video_scripts as restrictive for select to anon,authenticated using((not is_sample and status='published' and published_at<=now()) or public.has_permission('scripts.manage'));
drop policy if exists launch_regulator_parent on public.broker_regulations;
create policy launch_regulator_parent on public.broker_regulations as restrictive for select to anon,authenticated using(public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
drop policy if exists launch_promotion_parent on public.broker_promotions;
create policy launch_promotion_parent on public.broker_promotions as restrictive for select to anon,authenticated using(public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
drop policy if exists launch_review_parent on public.broker_reviews;
create policy launch_review_parent on public.broker_reviews as restrictive for select to anon,authenticated using(public.has_permission('brokers.manage') or user_id=auth.uid() or exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
-- These are existing bounded private projections, not new bypass functions.
create or replace function fx_private.banner_preview_rows() returns table(id uuid,title text,prompt_preview text,preview_image_url text,category text,tags text[],aspect_ratio text,language text,related_article_id uuid,publish_date date,published_at timestamptz,is_featured boolean,access_level text,is_sample boolean)
language sql stable security definer set search_path='' as $fn$
select p.id,p.title,left(p.prompt_text,160)||case when char_length(p.prompt_text)>160 then '…' else '' end,p.preview_image_url,p.category,p.tags,p.aspect_ratio,p.language,p.related_article_id,p.publish_date,p.published_at,p.is_featured,p.access_level,p.is_sample
from public.banner_prompts p where p.status='published' and not p.is_sample and p.published_at<=now() and public.member_feature_allowed('banner_prompts')
$fn$;
create or replace function fx_private.video_preview_rows() returns table(id uuid,title text,topic text,hook text,duration_seconds integer,language text,related_article_id uuid,publish_date date,published_at timestamptz,is_featured boolean,access_level text,is_sample boolean)
language sql stable security definer set search_path='' as $fn$
select p.id,p.title,p.topic,p.hook,p.duration_seconds,p.language,p.related_article_id,p.publish_date,p.published_at,p.is_featured,p.access_level,p.is_sample
from public.video_scripts p where p.status='published' and not p.is_sample and p.published_at<=now() and public.member_feature_allowed('video_scripts')
$fn$;
revoke all on function fx_private.banner_preview_rows(),fx_private.video_preview_rows() from public,anon,authenticated;
grant execute on function fx_private.banner_preview_rows(),fx_private.video_preview_rows() to anon,authenticated;
commit;
