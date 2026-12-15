-- Isolated review candidate only. Apply after assignment 001-B and restored-schema checks.
begin;
-- Existing profile owner/staff policy and protected-column trigger remain in place.
grant update(full_name) on public.profiles to authenticated;
-- Existing favourite_brokers ownership policy remains in place; only needed operations.
grant select(user_id,broker_id,notify), insert(user_id,broker_id), delete on public.favourite_brokers to authenticated;
drop policy if exists assignment002_favourites_active on public.favourite_brokers;
create policy assignment002_favourites_active on public.favourite_brokers as restrictive for all to authenticated
 using (exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active'))
 with check (exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active')
 and exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
commit;
