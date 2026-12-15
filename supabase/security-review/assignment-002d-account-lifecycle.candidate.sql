-- Review-only. Transactional Auth account lifecycle for the verified GoTrue schema.
-- No secrets or auth credentials leave PostgreSQL. Apply only after restored-schema rehearsal.
begin;
do $contract$
begin
 if not exists(select 1 from information_schema.columns where table_schema='auth' and table_name='users' and column_name='banned_until' and data_type='timestamp with time zone')
 or not exists(select 1 from information_schema.columns where table_schema='auth' and table_name='sessions' and column_name='user_id' and data_type='uuid')
 or not exists(select 1 from information_schema.columns where table_schema='auth' and table_name='refresh_tokens' and column_name='session_id' and data_type='uuid')
 then raise exception 'Unsupported Auth schema; do not install';end if;
end $contract$;
create schema if not exists fx_admin_private;
revoke all on schema fx_admin_private from public,anon,authenticated,service_role;
create or replace function public.fx_active_session()
returns boolean language sql stable security definer set search_path=pg_catalog as $fn$
 select auth.uid() is not null and exists(
  select 1 from auth.sessions s join auth.users u on u.id=s.user_id
  where s.user_id=auth.uid() and s.id::text=auth.jwt()->>'session_id'
  and (s.not_after is null or s.not_after>now())
  and (u.banned_until is null or u.banned_until<=now())
 )
$fn$;
revoke all on function public.fx_active_session() from public,anon,authenticated;
grant execute on function public.fx_active_session() to authenticated;
-- Preserve existing RLS boundaries, additionally reject revoked sessions even after restoration.
do $policies$
declare t text;
begin
 foreach t in array array['profiles','personal_trade_journal','personal_watchlist','personal_trading_plan','personal_alert_rules','saved_content','favourite_brokers','user_notifications'] loop
 execute format('create policy assignment002d_live_session on public.%I as restrictive for all to authenticated using (public.fx_active_session()) with check (public.fx_active_session())',t);
 end loop;
end $policies$;
-- Additional existing owner-scoped surfaces. These policies never grant access.
do $policies$
declare t text;
begin
 foreach t in array array['academy_progress','account_requests','admin_notes','ai_generations','ai_usage_logs','analytics_reports','broker_reviews','collection_items','community_comments','community_post_reports','community_posts','contact_messages','content_reports','daily_user_activity','ib_directory_profiles','ib_partnership_requests','media_library','notification_preferences','notifications','user_collections','user_consents','user_feature_access','user_preferences','user_roles'] loop
  if to_regclass('public.'||t) is not null then
   execute format('create policy assignment002d_live_session on public.%I as restrictive for all to authenticated using (public.fx_active_session()) with check (public.fx_active_session())',t);
  end if;
 end loop;
end $policies$;
-- Require actual active Auth session for privileged application predicates.
do $patch$
declare d text;
begin
 d:=pg_get_functiondef('public.has_permission(text)'::regprocedure);
 if strpos(d,'select exists')=0 then raise exception 'Unexpected permission function';end if;
 execute replace(d,'select exists','select public.fx_active_session() and exists');
 d:=pg_get_functiondef('public.has_role(text)'::regprocedure);
 if strpos(d,'select exists')=0 then raise exception 'Unexpected role function';end if;
 execute replace(d,'select exists','select public.fx_active_session() and exists');
 d:=pg_get_functiondef('public.is_staff()'::regprocedure);
 if strpos(d,'select exists')=0 then raise exception 'Unexpected staff function';end if;
 execute replace(d,'select exists','select public.fx_active_session() and exists');
 d:=pg_get_functiondef('public.my_permissions()'::regprocedure);
 if strpos(d,'select case when public.is_super_admin()')=0 then raise exception 'Unexpected permissions projection';end if;
 execute replace(d,'select case when public.is_super_admin()','select case when not public.fx_active_session() then array[]::text[] when public.is_super_admin()');
end $patch$;
-- Single transaction: ban/unban provider account, revoke all target sessions,
-- update application status and record verified actor. Never resurrect old refresh tokens.
create or replace function fx_admin_private.account_lifecycle(p_target uuid,p_action text,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $fn$
declare state text; old_ban timestamptz; v_revoked integer; changed integer;
begin
 if auth.uid() is null or not public.fx_active_session() or not public.is_staff() or not public.has_permission('users.manage')
 or p_target is null or p_target=auth.uid() or p_action is null or p_action not in ('suspend','restore','revoke_sessions')
 then raise exception 'Not authorized' using errcode='42501';end if;
 -- Lock target and role records; role assignment operations take a conflicting parent FK lock.
 select status into state from public.profiles where id=p_target for update;
 if not found or state not in ('active','suspended') then raise exception 'Target unavailable' using errcode='P0002';end if;
 if exists(select 1 from public.user_roles where user_id=p_target and role_key in ('administrator','super_admin')) then
 raise exception 'Protected administrator account' using errcode='42501';end if;
 select banned_until into old_ban from auth.users where id=p_target for update;
 if not found then raise exception 'Auth account unavailable' using errcode='P0002';end if;
 if p_action='restore' and state<>'suspended' then raise exception 'Target is not suspended';end if;
 if p_action='suspend' then
  update auth.users set banned_until=greatest(coalesce(old_ban,now()),now()+interval '100 years'),updated_at=now() where id=p_target;
 elsif p_action='restore' then
  update auth.users set banned_until=null,updated_at=now() where id=p_target;
 end if;
 -- Delete tokens before sessions for both legacy and HMAC refresh-token implementations.
 update auth.refresh_tokens set revoked=true,updated_at=now() where user_id=p_target::text and not revoked;
 delete from auth.sessions where user_id=p_target;
 get diagnostics v_revoked=row_count;
 if p_action<>'revoke_sessions' then
  update public.profiles set status=case when p_action='suspend' then 'suspended' else 'active' end,
  suspended_reason=case when p_action='suspend' then coalesce(nullif(left(btrim(p_reason),300),''),'Administrative suspension') else null end where id=p_target;
  get diagnostics changed=row_count;
  if changed<>1 then raise exception 'Profile update failed';end if;
 end if;
 insert into public.admin_audit_logs(actor_id,actor_email,action,resource,resource_id,summary,result)
 values(auth.uid(),(select email from public.profiles where id=auth.uid()),p_action,'profiles',p_target::text,jsonb_build_object('sessions_revoked',v_revoked),'success');
 return jsonb_build_object('ok',true,'sessions_revoked',v_revoked);
end $fn$;
revoke all on function fx_admin_private.account_lifecycle(uuid,text,text) from public,anon,authenticated,service_role;
create or replace function public.fx_admin_account_lifecycle(p_target uuid,p_action text,p_reason text default null)
returns jsonb language sql security definer set search_path=pg_catalog as $fn$
 select fx_admin_private.account_lifecycle(p_target,p_action,p_reason)
$fn$;
revoke all on function public.fx_admin_account_lifecycle(uuid,text,text) from public,anon,authenticated;
grant execute on function public.fx_admin_account_lifecycle(uuid,text,text) to authenticated;
-- Route legacy status mutation through the same authoritative transaction.
do $patch$
declare d text; a int; b int;
begin
 d:=pg_get_functiondef('public.fx_admin_module_update(text,text,jsonb)'::regprocedure);
 a:=strpos(d,' when ''users'' then' || chr(10) || '  if target=');
 b:=strpos(d,' when ''settings'' then' || chr(10) || '  setting:=');
 if a=0 or b<=a then raise exception 'Unexpected admin status implementation';end if;
 d:=substr(d,1,a-1)||' when ''users'' then
  if p_values->>''status'' not in (''active'',''suspended'') then raise exception ''Invalid account status'';end if;
  return fx_admin_private.account_lifecycle(target,case when p_values->>''status''=''suspended'' then ''suspend'' else ''restore'' end,null);
'||substr(d,b);
 execute d;
end $patch$;
commit;
