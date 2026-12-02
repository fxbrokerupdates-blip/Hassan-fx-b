-- Candidate migration, not applied to production. Keep staff management and public previews.
begin;
create or replace function public.member_feature_allowed(p_key text)
returns boolean language plpgsql stable security invoker set search_path=''
as $feature$
begin
  if p_key is null or p_key not in ('banner_prompts','video_scripts','ai_studio','saved_content','notifications') then return false; end if;
  if not coalesce((select f.enabled from public.feature_flags f where f.key=p_key),true) then return false; end if;
  -- Anonymous callers never query profile/access tables, even if table grants differ.
  if auth.uid() is null then return true; end if;
  return exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active')
    and not exists(select 1 from public.user_feature_access a where a.user_id=auth.uid() and a.feature_key=p_key and not a.enabled);
end;
$feature$;
revoke all on function public.member_feature_allowed(text) from public;
grant execute on function public.member_feature_allowed(text) to anon,authenticated,service_role;
drop policy if exists banner_prompts_read on public.banner_prompts;
create policy banner_prompts_read on public.banner_prompts for select to anon,authenticated
using(public.has_permission('prompts.manage') or (status='published' and public.member_feature_allowed('banner_prompts') and (access_level='public' or auth.uid() is not null)));
drop policy if exists video_scripts_read on public.video_scripts;
create policy video_scripts_read on public.video_scripts for select to anon,authenticated
using(public.has_permission('scripts.manage') or (status='published' and public.member_feature_allowed('video_scripts') and (access_level='public' or auth.uid() is not null)));
-- Do not deny owners access to existing private data for self-service export.
create policy saved_content_feature_insert on public.saved_content as restrictive for insert to authenticated with check(public.member_feature_allowed('saved_content'));
create policy collections_feature_insert on public.user_collections as restrictive for insert to authenticated with check(public.member_feature_allowed('saved_content'));
create policy collection_items_feature_insert on public.collection_items as restrictive for insert to authenticated with check(public.member_feature_allowed('saved_content'));
create policy user_notifications_feature_update on public.user_notifications as restrictive for update to authenticated using(public.member_feature_allowed('notifications')) with check(public.member_feature_allowed('notifications'));
commit;
