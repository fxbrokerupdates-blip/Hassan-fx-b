-- Reviewable reproduction of existing IB portal contracts for the disposable stack.
-- This is not a production migration. Never apply directly against existing deployed tables.
begin;
create table public.ib_programs(id uuid primary key default gen_random_uuid(),broker_id uuid not null references public.brokers(id) on delete cascade,program_kind text not null check(program_kind in ('ib','affiliate','hybrid')),title text not null check(length(title) between 1 and 160),description text not null check(length(description)<=2000),official_url text not null check(official_url ~ '^https://'),commission_basis text not null check(commission_basis in ('volume','cpa','varies','not_confirmed')),region_note text not null default 'Availability and terms vary by legal entity and jurisdiction.',source_checked_at timestamptz not null default now(),active boolean not null default false,unique(broker_id,program_kind));
create table public.ib_directory_profiles(user_id uuid primary key default auth.uid() references public.profiles(id) on delete cascade,display_name text not null check(length(trim(display_name)) between 2 and 100),region text not null check(length(trim(region)) between 2 and 100),bio text not null default '' check(length(bio)<=1000),status text not null default 'pending' check(status in ('pending','approved','rejected')),updated_at timestamptz not null default now());
create table public.ib_partnership_requests(id uuid primary key default gen_random_uuid(),user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,program_id uuid not null references public.ib_programs(id),message text not null check(length(trim(message)) between 10 and 1500),status text not null default 'pending' check(status in ('pending','reviewed','closed')),created_at timestamptz not null default now(),unique(user_id,program_id));
alter table public.ib_programs enable row level security;
alter table public.ib_directory_profiles enable row level security;
alter table public.ib_partnership_requests enable row level security;
revoke all on public.ib_programs,public.ib_directory_profiles,public.ib_partnership_requests from public,anon,authenticated;
grant select on public.ib_programs to anon,authenticated;
grant select(display_name,region,bio,status) on public.ib_directory_profiles to anon;
grant select,insert,update,delete on public.ib_directory_profiles,public.ib_partnership_requests to authenticated;
create policy programs_read on public.ib_programs for select to anon,authenticated using(active and exists(select 1 from public.brokers b where b.id=ib_programs.broker_id and b.status='active' and not b.is_sample));
-- Only the cookie-less public client can read other approved listings, and
-- its column grant excludes private user identifiers and timestamps. Signed-in
-- visitors use the same public rendering path; authenticated direct access is
-- restricted to owner or authorized staff by the separate policy below.
-- Reproduce the deployed legacy policy for migration rehearsal only.
-- ib-verification-candidate.sql immediately narrows this policy before app startup.
create policy directory_public on public.ib_directory_profiles for select to anon,authenticated using(status='approved');
create policy directory_owner_read on public.ib_directory_profiles for select to authenticated using(user_id=(select auth.uid()) or public.has_permission('brokers.manage'));
create policy directory_owner_insert on public.ib_directory_profiles for insert to authenticated with check(user_id=(select auth.uid()) and status='pending');
create policy directory_owner_edit on public.ib_directory_profiles for update to authenticated using(user_id=(select auth.uid()) and status='pending') with check(user_id=(select auth.uid()) and status='pending');
create policy directory_owner_delete on public.ib_directory_profiles for delete to authenticated using(user_id=(select auth.uid()));
create policy directory_staff_edit on public.ib_directory_profiles for update to authenticated using(public.has_permission('brokers.manage')) with check(public.has_permission('brokers.manage'));
create policy requests_insert on public.ib_partnership_requests for insert to authenticated with check(user_id=(select auth.uid()) and status='pending' and exists(select 1 from public.ib_programs p where p.id=program_id and p.active));
create policy requests_read on public.ib_partnership_requests for select to authenticated using(user_id=(select auth.uid()) or public.has_permission('brokers.manage'));
create policy requests_staff_update on public.ib_partnership_requests for update to authenticated using(public.has_permission('brokers.manage')) with check(public.has_permission('brokers.manage'));
create policy requests_owner_delete on public.ib_partnership_requests for delete to authenticated using(user_id=(select auth.uid()) and status='pending');
commit;
