-- Explicit applicant consent, exact reviewed destination, private durable delivery.
-- No contact is seeded and no external provider is activated by this migration.
begin;
create table public.ib_forward_contacts(
 id uuid primary key default gen_random_uuid(),
 program_id uuid not null references public.ib_programs(id) on delete restrict,
 recipient text not null check(length(recipient)<=254 and recipient ~ '^[A-Za-z0-9._%+!-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,63}$'),
 source_url text not null check(public.is_public_offer_evidence(source_url)),
 checked_at timestamptz not null check(isfinite(checked_at)),
 enabled boolean not null default false,
 unique(program_id,recipient)
);
create table public.ib_forward_deliveries(
 id uuid primary key default gen_random_uuid(),
 request_id uuid not null unique references public.ib_partnership_requests(id) on delete cascade,
 contact_id uuid not null references public.ib_forward_contacts(id) on delete restrict,
 recipient text not null,
 source_url text not null,
 applicant_email text not null,
 message text not null check(length(message) between 10 and 1500),
 consented_at timestamptz not null default now(),
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 status text not null default 'pending' check(status in ('pending','approved','claimed','retry','sent','failed','cancelled','rejected','suppressed')),
 attempts integer not null default 0 check(attempts between 0 and 3),
 next_attempt_at timestamptz not null default now(),
 claimed_at timestamptz,
 finished_at timestamptz,
 response_status integer check(response_status between 100 and 599)
);
alter table public.ib_forward_contacts enable row level security;
alter table public.ib_forward_deliveries enable row level security;
revoke all on public.ib_forward_contacts,public.ib_forward_deliveries from public,anon,authenticated;
grant select,insert,update,delete on public.ib_forward_contacts,public.ib_forward_deliveries to service_role;
create index ib_forward_due_idx on public.ib_forward_deliveries(next_attempt_at) where status in ('approved','retry');
-- Contacts contain only operator-approved business destinations. Ordinary members
-- cannot create, modify or discover contacts for retired or sample programs.
grant select(id,program_id,recipient,source_url,checked_at,enabled) on public.ib_forward_contacts to authenticated;
create policy ib_forward_contact_read on public.ib_forward_contacts for select to authenticated using (
 enabled and checked_at<=now() and checked_at>now()-interval '90 days'
 and exists(select 1 from public.ib_programs p join public.brokers b on b.id=p.broker_id where p.id=program_id and p.active and b.status='active' and not b.is_sample)
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null)
);
-- Do not expose recipient snapshots, email addresses or message through a
-- direct member table read. Staff see the same metadata via scoped RLS.
grant select(id,request_id,contact_id,status,consented_at,reviewed_at,attempts,finished_at,response_status) on public.ib_forward_deliveries to authenticated;
create policy ib_forward_delivery_read on public.ib_forward_deliveries for select to authenticated using (
 exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null)
 and exists(select 1 from public.ib_partnership_requests r where r.id=request_id and (r.user_id=auth.uid() or public.has_permission('brokers.manage')))
);
-- User action is transactionally bound to the exact destination and disclosure
-- displayed in the confirmation form, not just a mutable contact ID.
create function public.consent_ib_forward(p_request uuid,p_contact uuid,p_recipient text,p_source text,p_email text,p_message text)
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
create function public.cancel_ib_forward(p_request uuid) returns boolean language plpgsql security definer set search_path='' as $fn$
begin
 update public.ib_forward_deliveries d set status='cancelled',finished_at=now()
 where d.request_id=p_request and d.attempts=0 and d.status in ('pending','approved')
 and exists(select 1 from public.ib_partnership_requests r where r.id=d.request_id and r.user_id=auth.uid());
 return found;
end $fn$;
create function public.review_ib_forward(p_delivery uuid,p_approve boolean) returns boolean language plpgsql security definer set search_path='' as $fn$
begin
 if p_approve is null or not public.has_permission('brokers.manage') or not exists(select 1 from public.profiles where id=auth.uid() and status='active' and email_verified_at is not null) then raise exception 'Not authorized' using errcode='42501';end if;
 update public.ib_forward_deliveries d set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=now(),next_attempt_at=now(),finished_at=case when p_approve then null else now() end
 where d.id=p_delivery and d.status='pending' and exists(select 1 from public.ib_partnership_requests r where r.id=d.request_id and r.user_id<>auth.uid() and (not p_approve or r.status='reviewed'));
 return found;
end $fn$;
-- Service-side eligibility is rechecked immediately before every attempt.
-- A contact change, closed request, stale review, suspension or email change
-- suppresses transmission. No unapproved destination is selected by the worker.
create function public.ib_forward_allowed(p_delivery uuid,p_recipient text) returns boolean language sql stable security invoker set search_path='' as $fn$
 select exists(select 1 from public.ib_forward_deliveries d
 join public.ib_partnership_requests r on r.id=d.request_id and r.status='reviewed' and r.message=d.message
 join public.ib_forward_contacts c on c.id=d.contact_id and c.program_id=r.program_id and c.enabled and c.recipient=d.recipient and c.source_url=d.source_url and c.checked_at<=now() and c.checked_at>now()-interval '90 days'
 join public.ib_programs ip on ip.id=r.program_id and ip.active
 join public.brokers b on b.id=ip.broker_id and b.status='active' and not b.is_sample
 join public.profiles p on p.id=r.user_id and p.status='active' and p.email_verified_at is not null and p.email=d.applicant_email
 join public.profiles reviewer on reviewer.id=d.reviewed_by and reviewer.status='active' and reviewer.email_verified_at is not null
 where d.id=p_delivery and d.recipient=p_recipient and d.reviewed_by is not null and d.reviewed_at is not null and d.reviewed_at>now()-interval '12 hours'
 and d.status in ('approved','claimed','retry') and d.consented_at>now()-interval '90 days')
$fn$;
create function public.claim_ib_forward(p_recipient text,p_limit integer default 4) returns table(delivery_id uuid,recipient text,applicant_email text,message text,attempts integer) language plpgsql security invoker set search_path='' as $fn$
begin
 update public.ib_forward_deliveries d set status=case when d.attempts>=3 or d.reviewed_at<=now()-interval '12 hours' then 'failed' else 'retry' end,next_attempt_at=now(),finished_at=case when d.attempts>=3 or d.reviewed_at<=now()-interval '12 hours' then now() else null end
 where d.recipient=p_recipient and d.status='claimed' and d.claimed_at<now()-interval '5 minutes';
 update public.ib_forward_deliveries d set status='suppressed',finished_at=now() where d.recipient=p_recipient and d.status in ('approved','retry') and not public.ib_forward_allowed(d.id,p_recipient);
 return query with due as (select d.id from public.ib_forward_deliveries d where d.recipient=p_recipient and d.status in ('approved','retry') and d.attempts<3 and d.next_attempt_at<=now() order by d.next_attempt_at,d.id for update skip locked limit greatest(0,least(coalesce(p_limit,0),4)))
 update public.ib_forward_deliveries d set status='claimed',attempts=d.attempts+1,claimed_at=now() from due where d.id=due.id returning d.id,d.recipient,d.applicant_email,d.message,d.attempts;
end $fn$;
revoke all on function public.consent_ib_forward(uuid,uuid,text,text,text,text),public.cancel_ib_forward(uuid),public.review_ib_forward(uuid,boolean),public.ib_forward_allowed(uuid,text),public.claim_ib_forward(text,integer) from public,anon,authenticated;
grant execute on function public.consent_ib_forward(uuid,uuid,text,text,text,text),public.cancel_ib_forward(uuid),public.review_ib_forward(uuid,boolean) to authenticated;
grant execute on function public.ib_forward_allowed(uuid,text),public.claim_ib_forward(text,integer) to service_role;
commit;
