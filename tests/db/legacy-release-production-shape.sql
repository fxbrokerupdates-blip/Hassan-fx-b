-- Observed production-only schema objects (2026-12-05), synthetic stack only.
begin;
CREATE INDEX community_comments_post_status ON public.community_comments USING btree (post_id, status, created_at);
CREATE INDEX community_posts_status_date ON public.community_posts USING btree (status, created_at DESC);
CREATE INDEX personal_alert_rules_owner ON public.personal_alert_rules USING btree (user_id);
CREATE INDEX personal_trade_journal_owner_date ON public.personal_trade_journal USING btree (user_id, opened_at DESC);
CREATE OR REPLACE FUNCTION fx_private.banner_preview()
 RETURNS TABLE(id uuid, title text, prompt_preview text, preview_image_url text, category text, tags text[], aspect_ratio text, language text, related_article_id uuid, publish_date date, published_at timestamp with time zone, is_featured boolean, access_level text, is_sample boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$select b.id,b.title,left(b.prompt_text,160)||case when char_length(b.prompt_text)>160 then '…' else '' end,b.preview_image_url,b.category,b.tags,b.aspect_ratio,b.language,b.related_article_id,b.publish_date,b.published_at,b.is_featured,b.access_level,b.is_sample from public.banner_prompts b where b.status='published' and b.published_at<=now() and not b.is_sample$function$;
CREATE OR REPLACE FUNCTION fx_private.script_preview()
 RETURNS TABLE(id uuid, title text, topic text, hook text, duration_seconds integer, language text, related_article_id uuid, publish_date date, published_at timestamp with time zone, is_featured boolean, access_level text, is_sample boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$select v.id,v.title,v.topic,v.hook,v.duration_seconds,v.language,v.related_article_id,v.publish_date,v.published_at,v.is_featured,v.access_level,v.is_sample from public.video_scripts v where v.status='published' and v.published_at<=now() and not v.is_sample$function$;
revoke all on function fx_private.banner_preview() from public;
grant execute on function fx_private.banner_preview() to anon,authenticated,service_role;
revoke all on function fx_private.script_preview() from public;
grant execute on function fx_private.script_preview() to anon,authenticated,service_role;
create or replace view public.banner_prompts_preview with(security_invoker=true) as SELECT id,
    title,
    prompt_preview,
    preview_image_url,
    category,
    tags,
    aspect_ratio,
    language,
    related_article_id,
    publish_date,
    published_at,
    is_featured,
    access_level,
    is_sample
   FROM fx_private.banner_preview() banner_preview(id, title, prompt_preview, preview_image_url, category, tags, aspect_ratio, language, related_article_id, publish_date, published_at, is_featured, access_level, is_sample);
create or replace view public.video_scripts_preview with(security_invoker=true) as SELECT id,
    title,
    topic,
    hook,
    duration_seconds,
    language,
    related_article_id,
    publish_date,
    published_at,
    is_featured,
    access_level,
    is_sample
   FROM fx_private.script_preview() script_preview(id, title, topic, hook, duration_seconds, language, related_article_id, publish_date, published_at, is_featured, access_level, is_sample);
commit;
