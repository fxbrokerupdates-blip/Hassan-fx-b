-- Schema-only reconciliation for a fresh isolated FX database.
-- Derived from deployed catalog metadata, never from user records.
-- Do not apply to existing production tables.
begin;
create schema if not exists fx_private;
revoke all on schema fx_private from public;
grant usage on schema fx_private to anon,authenticated,service_role;
create table public.academy_lessons(slug text primary key check(slug ~ '^[a-z0-9-]{2,80}$'),level text not null check(level in ('beginner','intermediate','advanced')),title text not null check(length(title)<=160),sort_order integer not null,body text not null check(length(body)<=12000),quiz jsonb not null,published boolean not null default false);
create table public.academy_progress(user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,lesson_slug text not null references public.academy_lessons(slug) on delete cascade,completed boolean not null default false,updated_at timestamptz not null default now(),primary key(user_id,lesson_slug));
create table public.broker_profile_sources(broker_id uuid not null references public.brokers(id) on delete cascade,label text not null,url text not null check(url ~ '^https://'),source_kind text not null check(source_kind in ('broker_disclosure','regulator_register')),checked_at timestamptz not null default now(),primary key(broker_id,url));
create table public.community_posts(id uuid primary key default gen_random_uuid(),user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,display_name text not null check(length(trim(display_name)) between 2 and 60),category text not null check(category in ('education','market-discussion','trade-idea','risk-management')),title text not null check(length(trim(title)) between 5 and 160),body text not null check(length(trim(body)) between 20 and 4000),status text not null default 'pending' check(status in ('pending','approved','rejected')),created_at timestamptz not null default now());
create table public.community_comments(id uuid primary key default gen_random_uuid(),post_id uuid not null references public.community_posts(id) on delete cascade,user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,display_name text not null check(length(trim(display_name)) between 2 and 60),body text not null check(length(trim(body)) between 5 and 1500),status text not null default 'pending' check(status in ('pending','approved','rejected')),created_at timestamptz not null default now());
create table public.community_post_reports(id uuid primary key default gen_random_uuid(),post_id uuid not null references public.community_posts(id) on delete cascade,user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,reason text not null check(reason in ('spam','scam','harassment','misleading','other')),status text not null default 'pending' check(status in ('pending','reviewed')),created_at timestamptz not null default now(),unique(post_id,user_id));
create table public.macro_source_health(provider text primary key check(provider in ('BIS','World Bank','ECB')),last_success timestamptz,last_attempt timestamptz,last_error text);
create table public.market_intelligence_health(provider text primary key check(provider in ('ECB FX','CFTC')),last_attempt timestamptz,last_success timestamptz,last_error text);
do $tables$ declare t text; begin
foreach t in array array['academy_lessons','academy_progress','broker_profile_sources','community_posts','community_comments','community_post_reports','macro_source_health','market_intelligence_health'] loop
execute format('alter table public.%I enable row level security',t);
execute format('revoke all on public.%I from public,anon,authenticated',t);
execute format('grant all on public.%I to service_role',t);
end loop;
end $tables$;
grant select on public.academy_lessons,public.broker_profile_sources,public.macro_source_health,public.market_intelligence_health to anon,authenticated;
grant select,insert,update,delete on public.academy_progress to authenticated;
grant select(id,display_name,category,title,body,status,created_at) on public.community_posts to anon;
grant select(id,post_id,display_name,body,status,created_at) on public.community_comments to anon;
grant select,delete on public.community_posts,public.community_comments to authenticated;
grant select on public.community_post_reports to authenticated;
grant insert(user_id,display_name,category,title,body) on public.community_posts to authenticated;
grant insert(user_id,post_id,display_name,body) on public.community_comments to authenticated;
grant insert(user_id,post_id,reason) on public.community_post_reports to authenticated;
grant update(status) on public.community_posts,public.community_comments,public.community_post_reports to authenticated;
create policy lesson_read on public.academy_lessons for select to anon,authenticated using(published);
create policy progress_owner on public.academy_progress for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()) and exists(select 1 from public.academy_lessons l where l.slug=lesson_slug and l.published));
create policy broker_sources_public on public.broker_profile_sources for select to anon,authenticated using(exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
create policy macro_health_public_read on public.macro_source_health for select to anon,authenticated using(true);
create policy intelligence_health_read on public.market_intelligence_health for select to anon,authenticated using(true);
-- A narrowly scoped private predicate exposes only an already-public post's existence.
create function fx_private.approved_community_post(p_id uuid) returns boolean language sql stable security definer set search_path='' as $fn$
select exists(select 1 from public.community_posts p where p.id=p_id and p.status='approved')
$fn$;
revoke all on function fx_private.approved_community_post(uuid) from public,anon,authenticated;
grant execute on function fx_private.approved_community_post(uuid) to anon,authenticated;
create policy post_public on public.community_posts for select to anon using(status='approved');
create policy comment_public on public.community_comments for select to anon using(status='approved' and fx_private.approved_community_post(post_id));
create policy post_owner_staff on public.community_posts for select to authenticated using(user_id=(select auth.uid()) or public.has_permission('content_reports.manage'));
create policy comment_owner_staff on public.community_comments for select to authenticated using(user_id=(select auth.uid()) or public.has_permission('content_reports.manage'));
create policy report_read on public.community_post_reports for select to authenticated using(user_id=(select auth.uid()) or public.has_permission('content_reports.manage'));
create policy post_insert on public.community_posts for insert to authenticated with check(user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy comment_insert on public.community_comments for insert to authenticated with check(user_id=(select auth.uid()) and status='pending' and fx_private.approved_community_post(post_id) and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy report_insert on public.community_post_reports for insert to authenticated with check(user_id=(select auth.uid()) and status='pending' and fx_private.approved_community_post(post_id) and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy post_moderate on public.community_posts for update to authenticated using(public.has_permission('content_reports.manage')) with check(public.has_permission('content_reports.manage'));
create policy comment_moderate on public.community_comments for update to authenticated using(public.has_permission('content_reports.manage')) with check(public.has_permission('content_reports.manage'));
create policy report_moderate on public.community_post_reports for update to authenticated using(public.has_permission('content_reports.manage')) with check(public.has_permission('content_reports.manage'));
create policy post_delete on public.community_posts for delete to authenticated using(user_id=(select auth.uid()) and status='pending');
create policy comment_delete on public.community_comments for delete to authenticated using(user_id=(select auth.uid()) and status='pending');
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
commit;
