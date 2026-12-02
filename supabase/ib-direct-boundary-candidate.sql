-- Review-only IB direct API boundary correction, tested on isolated development.
begin;
-- The public invoker projection is now the only anonymous directory interface.
drop policy directory_public on public.ib_directory_profiles;
revoke select(display_name,region,bio,status) on public.ib_directory_profiles from anon;
-- Active and verified accounts only, including direct PostgREST callers.
alter policy directory_owner_insert on public.ib_directory_profiles with check (
 user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null)
);
alter policy directory_owner_edit on public.ib_directory_profiles using (
 user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null)
) with check (
 user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null)
);
alter policy requests_insert on public.ib_partnership_requests with check (
 user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null)
 and exists(select 1 from public.ib_programs p where p.id=program_id and p.active)
);
-- Staff review may change status, never the applicant or message.
revoke update on public.ib_partnership_requests from authenticated;
grant update(status) on public.ib_partnership_requests to authenticated;
commit;
