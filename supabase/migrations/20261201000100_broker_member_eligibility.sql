-- Enforce member broker eligibility at the database boundary, including direct REST.
-- A duplicate active review makes this migration fail rather than silently deleting data.
begin;
create unique index broker_reviews_one_open_user_review
  on public.broker_reviews (broker_id,user_id)
  where user_id is not null and review_type='user' and status in ('pending','approved');

drop policy broker_reviews_user_insert on public.broker_reviews;
create policy broker_reviews_user_insert on public.broker_reviews for insert to authenticated
  with check (
    user_id=auth.uid() and review_type='user' and status='pending'
    and rating between 1 and 5 and rating=trunc(rating)
    and char_length(trim(title)) between 5 and 160
    and char_length(trim(body)) between 30 and 3000
    and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null)
    and exists(select 1 from public.feature_flags f where f.key='user_reviews' and f.enabled)
    and exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample)
  );

drop policy favourite_brokers_own on public.favourite_brokers;
create policy favourite_brokers_own_read on public.favourite_brokers for select to authenticated
  using (user_id=auth.uid());
create policy favourite_brokers_own_delete on public.favourite_brokers for delete to authenticated
  using (user_id=auth.uid());
create policy favourite_brokers_eligible_insert on public.favourite_brokers for insert to authenticated
  with check (user_id=auth.uid()
    and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active')
    and exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
create policy favourite_brokers_eligible_update on public.favourite_brokers for update to authenticated
  using (user_id=auth.uid())
  with check (user_id=auth.uid()
    and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active')
    and exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample));
commit;
