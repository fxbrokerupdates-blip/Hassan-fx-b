begin;
-- Existing owner policies remain in place; restrict browser access for suspended or unverified users.
create policy price_rules_active_member on public.personal_alert_rules as restrictive for all to authenticated
 using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null))
 with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null));
create policy price_history_active_member on public.price_alert_history as restrictive for select to authenticated
 using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null));
create policy economic_preferences_active_member on public.economic_alert_preferences as restrictive for all to authenticated
 using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null))
 with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.status='active' and p.email_verified_at is not null));
commit;