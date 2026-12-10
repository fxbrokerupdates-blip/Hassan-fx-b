-- Isolated projection reconciliation, separated so the legacy snapshot can precede member-feature access.
begin;
-- Keep intentional truncated guest previews without exposing full text or
-- relying on a security-definer view. These functions return fixed safe columns
-- and never accept caller-supplied SQL, identifiers or filters.
create function fx_private.banner_preview_rows() returns table(id uuid,title text,prompt_preview text,preview_image_url text,category text,tags text[],aspect_ratio text,language text,related_article_id uuid,publish_date date,published_at timestamptz,is_featured boolean,access_level text,is_sample boolean)
language sql stable security definer set search_path='' as $fn$
select p.id,p.title,left(p.prompt_text,160)||case when char_length(p.prompt_text)>160 then '…' else '' end,p.preview_image_url,p.category,p.tags,p.aspect_ratio,p.language,p.related_article_id,p.publish_date,p.published_at,p.is_featured,p.access_level,p.is_sample from public.banner_prompts p where p.status='published' and public.member_feature_allowed('banner_prompts')
$fn$;
create function fx_private.video_preview_rows() returns table(id uuid,title text,topic text,hook text,duration_seconds integer,language text,related_article_id uuid,publish_date date,published_at timestamptz,is_featured boolean,access_level text,is_sample boolean)
language sql stable security definer set search_path='' as $fn$
select p.id,p.title,p.topic,p.hook,p.duration_seconds,p.language,p.related_article_id,p.publish_date,p.published_at,p.is_featured,p.access_level,p.is_sample from public.video_scripts p where p.status='published' and public.member_feature_allowed('video_scripts')
$fn$;
revoke all on function fx_private.banner_preview_rows(),fx_private.video_preview_rows() from public,anon,authenticated;
grant execute on function fx_private.banner_preview_rows(),fx_private.video_preview_rows() to anon,authenticated;
create or replace view public.banner_prompts_preview with(security_invoker=true) as select * from fx_private.banner_preview_rows();
create or replace view public.video_scripts_preview with(security_invoker=true) as select * from fx_private.video_preview_rows();
-- The hosted legacy views previously depended on these older private
-- SECURITY DEFINER projections, which do not enforce member-feature gates.
-- Remove only the two reviewed obsolete entry points after view replacement.
-- No CASCADE: an unexpected dependent object must stop the migration.
drop function if exists fx_private.banner_preview();
drop function if exists fx_private.script_preview();
commit;
