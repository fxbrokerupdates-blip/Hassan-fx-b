-- Additive IB security upgrade. Preserve all delivery rows and prior migration bytes.
begin;
create function fx_private.consent_ib_forward(p_request uuid,p_contact uuid,p_recipient text,p_source text,p_email text,p_message text)
returns boolean language plpgsql security definer set search_path='' as $fn$
declare r public.ib_partnership_requests; c public.ib_forward_contacts; e text;
begin
 select * into r from public.ib_partnership_requests where id=p_request and user_id=auth.uid() and status in ('pending','reviewed') for update;
 if r.id is null then return false; end if;
 select email into e from public.profiles where id=auth.uid() and status='active' and email_verified_at is not null;
 select * into c from public.ib_forward_contacts where id=p_contact and program_id=r.program_id and enabled and checked_at<=now() and checked_at>now()-interval '90 days' for share;
 if e is null or c.id is null or e is distinct from p_email or r.message is distinct from p_message or c.recipient is distinct from p_recipient or c.source_url is distinct from p_source
 or not exists(select 1 from public.ib_programs p join public.brokers b on b.id=p.broker_id where p.id=r.program_id and p.active and b.status='active' and not b.is_sample) then return false; end if;
 insert into public.ib_forward_deliveries(request_id,contact_id,recipient,source_url,applicant_email,message) values(r.id,c.id,c.recipient,c.source_url,e,r.message) on conflict(request_id) do nothing;
 return found;
end $fn$;
revoke all on function fx_private.consent_ib_forward(uuid,uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function fx_private.consent_ib_forward(uuid,uuid,text,text,text,text) to authenticated;
create or replace function public.consent_ib_forward(p_request uuid,p_contact uuid,p_recipient text,p_source text,p_email text,p_message text) returns boolean language sql security invoker set search_path='' as $wrapper$
 select fx_private.consent_ib_forward(p_request,p_contact,p_recipient,p_source,p_email,p_message)
$wrapper$;
revoke all on function public.consent_ib_forward(uuid,uuid,text,text,text,text) from public,anon;
create function fx_private.cancel_ib_forward(p_request uuid) returns boolean language plpgsql security definer set search_path='' as $fn$
begin
 update public.ib_forward_deliveries d set status='cancelled',finished_at=now()
 where d.request_id=p_request and d.attempts=0 and d.status in ('pending','approved')
 and exists(select 1 from public.ib_partnership_requests r where r.id=d.request_id and r.user_id=auth.uid());
 return found;
end $fn$;
revoke all on function fx_private.cancel_ib_forward(uuid) from public,anon,authenticated;
grant execute on function fx_private.cancel_ib_forward(uuid) to authenticated;
create or replace function public.cancel_ib_forward(p_request uuid) returns boolean language sql security invoker set search_path='' as $wrapper$
 select fx_private.cancel_ib_forward(p_request)
$wrapper$;
revoke all on function public.cancel_ib_forward(uuid) from public,anon;
create function fx_private.review_ib_forward(p_delivery uuid,p_approve boolean) returns boolean language plpgsql security definer set search_path='' as $fn$
begin
 if p_approve is null or not public.has_permission('brokers.manage') or not exists(select 1 from public.profiles where id=auth.uid() and status='active' and email_verified_at is not null) then raise exception 'Not authorized' using errcode='42501';end if;
 update public.ib_forward_deliveries d set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=now(),next_attempt_at=now(),finished_at=case when p_approve then null else now() end
 where d.id=p_delivery and d.status='pending' and exists(select 1 from public.ib_partnership_requests r where r.id=d.request_id and r.user_id<>auth.uid() and (not p_approve or r.status='reviewed'));
 return found;
end $fn$;
revoke all on function fx_private.review_ib_forward(uuid,boolean) from public,anon,authenticated;
grant execute on function fx_private.review_ib_forward(uuid,boolean) to authenticated;
create or replace function public.review_ib_forward(p_delivery uuid,p_approve boolean) returns boolean language sql security invoker set search_path='' as $wrapper$
 select fx_private.review_ib_forward(p_delivery,p_approve)
$wrapper$;
revoke all on function public.review_ib_forward(uuid,boolean) from public,anon;
create or replace function public.ib_forward_allowed(p_delivery uuid,p_recipient text) returns boolean language sql stable security invoker set search_path='' as $fn$
 select exists(select 1 from public.ib_forward_deliveries d
 join public.ib_partnership_requests r on r.id=d.request_id and r.status='reviewed' and r.message=d.message
 join public.ib_forward_contacts c on c.id=d.contact_id and c.program_id=r.program_id and c.enabled and c.recipient=d.recipient and c.source_url=d.source_url and c.checked_at<=now() and c.checked_at>now()-interval '90 days'
 join public.ib_programs ip on ip.id=r.program_id and ip.active
 join public.brokers b on b.id=ip.broker_id and b.status='active' and not b.is_sample
 join public.profiles p on p.id=r.user_id and p.status='active' and p.email_verified_at is not null and p.email=d.applicant_email
 join public.profiles reviewer on reviewer.id=d.reviewed_by and reviewer.status='active' and reviewer.email_verified_at is not null
 where d.id=p_delivery and d.recipient=p_recipient and d.reviewed_by is not null and d.reviewed_at is not null and d.reviewed_at>now()-interval '12 hours'
 and exists(select 1 from public.user_roles ur left join public.role_permissions rp on rp.role_key=ur.role_key where ur.user_id=reviewer.id and (ur.role_key='super_admin' or rp.permission_key='brokers.manage'))
 and d.status in ('approved','claimed','retry') and d.consented_at>now()-interval '90 days')
$fn$;
commit;
