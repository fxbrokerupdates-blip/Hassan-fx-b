-- Review-only candidate: publish only a narrow editorial evidence-review status.
-- Apply only to isolated/test databases until production migration authorized.
begin;
alter table public.ib_verification_evidence
 add column publish_review_status boolean not null default false,
 add column public_review_confirmed boolean not null default false,
 add constraint ib_public_review_requires_consent check (
  not public_review_confirmed or (status='verified' and publish_review_status and public.is_public_offer_evidence(source_url))
 );
create or replace function public.ib_evidence_transition_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if new.user_id<>old.user_id then raise exception 'Evidence owner immutable'; end if;
 if new.status<>'pending' then
   if new.source_url<>old.source_url or new.evidence_note<>old.evidence_note or new.submitted_at<>old.submitted_at or new.publish_review_status<>old.publish_review_status then raise exception 'Evidence content and consent immutable during review'; end if;
   if (new.status in ('verified','rejected') and old.status<>'pending') or (new.status='revoked' and old.status<>'verified') then raise exception 'Invalid evidence review transition'; end if;
 end if;
 return new;
end;
$$;
revoke all on function public.ib_evidence_transition_guard() from public,anon,authenticated;
-- The private projection cannot disclose a user ID, source URL, private note,
-- reviewer, contact data or verification scope. No badge if review is stale,
-- revoked, unconsented, unapproved or the member is suspended.
create function fx_private.ib_directory_public_rows() returns table(display_name text,region text,bio text,reviewed_evidence boolean)
language sql stable security definer set search_path='' as $fn$
 select d.display_name,d.region,d.bio,coalesce(e.status='verified' and e.public_review_confirmed and e.publish_review_status and e.reviewed_at>=now()-interval '180 days' and e.reviewed_at<=now(),false)
 from public.ib_directory_profiles d
 join public.profiles p on p.id=d.user_id and p.status='active' and p.email_verified_at is not null
 left join public.ib_verification_evidence e on e.user_id=d.user_id
 where d.status='approved'
$fn$;
revoke all on function fx_private.ib_directory_public_rows() from public,anon,authenticated;
grant execute on function fx_private.ib_directory_public_rows() to anon,authenticated;
create view public.ib_directory_public with(security_invoker=true) as select * from fx_private.ib_directory_public_rows();
revoke all on public.ib_directory_public from public,anon,authenticated;
grant select on public.ib_directory_public to anon,authenticated;
commit;
