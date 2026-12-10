-- Candidate, only isolated acceptance; retain existing role model and grants.
begin;
create or replace function public.protect_role_changes()
returns trigger language plpgsql security definer set search_path='' as $role_guard$
begin
  if public.is_trusted_backend() then
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
  if not public.has_permission('roles.manage') then raise exception 'Role management permission required' using errcode='42501'; end if;
  if tg_op in ('UPDATE','DELETE') then
    if old.role_key in ('super_admin','administrator') and not public.is_super_admin() then raise exception 'Privileged role protected' using errcode='42501'; end if;
    if old.user_id=auth.uid() and old.role_key='super_admin' then raise exception 'Cannot remove own Super Admin role' using errcode='42501'; end if;
  end if;
  if tg_op in ('INSERT','UPDATE') then
    if new.role_key in ('super_admin','administrator') and not public.is_super_admin() then raise exception 'Privileged role protected' using errcode='42501'; end if;
    return new;
  end if;
  return old;
end;
$role_guard$;
-- Invoker preserves existing RLS and role-change trigger. One transaction prevents partial assignment.
create or replace function public.replace_member_roles(p_user uuid,p_roles text[])
returns text[] language plpgsql security invoker set search_path='' as $replace_roles$
declare wanted text[];
begin
  if not public.has_permission('roles.manage') then raise exception 'Role management permission required' using errcode='42501'; end if;
  if p_user is null or p_roles is null or cardinality(p_roles)>30 or exists(select 1 from unnest(p_roles) x where x is null or not exists(select 1 from public.roles r where r.key=x)) then raise exception 'Invalid role selection'; end if;
  if not exists(select 1 from public.profiles where id=p_user) then raise exception 'Account not found'; end if;
  -- Serialize replacement on the target, including empty role sets.
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  select array_agg(distinct x order by x) into wanted from unnest(p_roles||array['member']) x;
  if p_user=auth.uid() and public.is_super_admin() and not ('super_admin'=any(wanted)) then raise exception 'Cannot remove own Super Admin role' using errcode='42501';end if;
  delete from public.user_roles where user_id=p_user and not(role_key=any(wanted));
  insert into public.user_roles(user_id,role_key,assigned_by) select p_user,x,auth.uid() from unnest(wanted) x where not exists(select 1 from public.user_roles r where r.user_id=p_user and r.role_key=x);
  return wanted;
end;
$replace_roles$;
revoke all on function public.replace_member_roles(uuid,text[]) from public,anon,authenticated;
grant execute on function public.replace_member_roles(uuid,text[]) to authenticated;
-- A suspended Super Admin must not retain direct permissions to change the role map.
drop policy role_permissions_write on public.role_permissions;
create policy role_permissions_write on public.role_permissions for all to authenticated using(public.is_super_admin() and public.has_permission('roles.manage')) with check(public.is_super_admin() and public.has_permission('roles.manage'));
commit;
