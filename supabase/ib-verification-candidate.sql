-- Review candidate for IB evidence. Apply to the disposable stack only until
-- separately approved for the deployed schema. Listing approval != verification.
begin;
-- Production metadata audit confirmed this legacy policy exists with SELECT
-- for anon AND authenticated. Apply the correction atomically with evidence.
-- Unexpected schema drift must fail the transaction rather than silently pass.
do $preflight$
begin
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='ib_directory_profiles' and policyname='directory_public' and cmd='SELECT' and roles @> array['anon'::name]) then
  raise exception 'Unexpected IB public directory policy; review schema before proceeding';
 end if;
 if has_column_privilege('anon','public.ib_directory_profiles','user_id','SELECT') then
  raise exception 'Unexpected anonymous private identifier grant; review schema before proceeding';
 end if;
end;
$preflight$;
alter policy directory_public on public.ib_directory_profiles to anon using(status='approved');
create table public.ib_verification_evidence (
 user_id uuid primary key references public.ib_directory_profiles(user_id) on delete cascade,
 source_url text not null check (length(source_url) between 12 and 500 and source_url ~ '^https://[A-Za-z0-9]'),
 evidence_note text not null check (length(trim(evidence_note)) between 20 and 1000),
 status text not null default 'pending' check (status in ('pending','verified','rejected','revoked')),
 submitted_at timestamptz not null default now(),
 reviewed_at timestamptz,
 reviewed_by uuid references public.profiles(id),
 review_note text check (length(review_note)<=1000),
 check ((status='pending' and reviewed_at is null and reviewed_by is null and review_note is null)
     or (status<>'pending' and reviewed_at is not null and reviewed_by is not null and length(trim(coalesce(review_note,'')))>=20))
);
alter table public.ib_verification_evidence enable row level security;
revoke all on public.ib_verification_evidence from public,anon,authenticated;
grant select,insert,update,delete on public.ib_verification_evidence to authenticated;
create policy ib_evidence_read on public.ib_verification_evidence for select to authenticated
 using (user_id=auth.uid() or public.has_permission('brokers.manage'));
create policy ib_evidence_owner_insert on public.ib_verification_evidence for insert to authenticated
 with check (user_id=auth.uid() and status='pending' and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy ib_evidence_owner_edit on public.ib_verification_evidence for update to authenticated
 using (user_id=auth.uid() and status in ('pending','rejected','revoked'))
 with check (user_id=auth.uid() and status='pending' and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy ib_evidence_owner_delete on public.ib_verification_evidence for delete to authenticated using (user_id=auth.uid());
create policy ib_evidence_staff_decision on public.ib_verification_evidence for update to authenticated
 using (public.has_permission('brokers.manage') and user_id<>auth.uid())
 with check (public.has_permission('brokers.manage') and user_id<>auth.uid() and status in ('verified','rejected','revoked') and reviewed_by=auth.uid());
-- Ensure direct requests cannot rewrite evidence during staff decisions, or
-- jump from rejected/revoked to verified without a fresh applicant submission.
create function public.ib_evidence_transition_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if new.user_id<>old.user_id then raise exception 'Evidence owner immutable'; end if;
 if new.status<>'pending' then
   if new.source_url<>old.source_url or new.evidence_note<>old.evidence_note or new.submitted_at<>old.submitted_at then raise exception 'Evidence content immutable during review'; end if;
   if (new.status in ('verified','rejected') and old.status<>'pending') or (new.status='revoked' and old.status<>'verified') then raise exception 'Invalid evidence review transition'; end if;
 end if;
 return new;
end;
$$;
revoke all on function public.ib_evidence_transition_guard() from public,anon,authenticated;
create trigger ib_evidence_transition before update on public.ib_verification_evidence for each row execute function public.ib_evidence_transition_guard();
commit;
