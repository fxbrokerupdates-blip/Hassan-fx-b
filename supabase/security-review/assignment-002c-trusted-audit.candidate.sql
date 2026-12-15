-- Review-only: trusted server audit submission, complementary to Assignment 001-B.
begin;
create or replace function public.fx_trusted_admin_audit(p_actor uuid,p_action text,p_resource text,p_resource_id text,p_summary jsonb,p_result text)
returns void language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $fn$
begin
 if not public.is_trusted_backend() or p_actor is null or not exists(
  select 1 from public.profiles p join public.user_roles ur on ur.user_id=p.id join public.roles r on r.key=ur.role_key
  where p.id=p_actor and p.status='active' and r.is_staff
 ) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action is null or p_resource is null or length(p_action) not between 1 and 80 or length(p_resource) not between 1 and 80 or length(coalesce(p_resource_id,''))>120 or p_result is null or p_result not in ('success','failure') or p_summary is null or jsonb_typeof(p_summary)<>'object' or octet_length(p_summary::text)>8192 then raise exception 'Invalid audit record' using errcode='22023';end if;
 insert into public.admin_audit_logs(actor_id,actor_email,action,resource,resource_id,summary,result)
 values(p_actor,(select email from public.profiles where id=p_actor),p_action,p_resource,p_resource_id,p_summary,p_result);
end $fn$;
revoke all on function public.fx_trusted_admin_audit(uuid,text,text,text,jsonb,text) from public,anon,authenticated;
grant execute on function public.fx_trusted_admin_audit(uuid,text,text,text,jsonb,text) to service_role;
-- Direct staff RPC submissions are not evidence of a server operation.
revoke execute on function public.log_admin_action(text,text,text,jsonb,text) from public,anon,authenticated;
revoke insert,update,delete,truncate on public.admin_audit_logs from public,anon,authenticated;
commit;
