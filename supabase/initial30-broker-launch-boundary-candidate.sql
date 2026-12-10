-- Owner-approved initial 30 broker launch boundary. Candidate only; apply after production backup/restore and release acceptance.
-- All 100 rows retained. Existing approval timestamp must be set only after exact snapshot review.
drop policy if exists launch_initial30_brokers on public.brokers;
create policy launch_initial30_brokers on public.brokers as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or (
 status='active' and not is_sample and slug in ('exness', 'xm', 'octa', 'hfm', 'd-prime', 'fbs', 'justmarkets', 'ic-markets', 'vantage', 'fxpro', 'fxtm', 'roboforex', 'instaforex', 'liteforex', 'fp-markets', 'pepperstone', 'tickmill', 'pu-prime', 'vt-markets', 'tmgm', 'multibank-group', 'eightcap', 'avatrade', 'axi', 'ironfx', 'blackbull', 'hantec-markets', 'equiti', 'fxgt', 'atfx')
 and last_verified_at is not null and isfinite(last_verified_at) and last_verified_at<=now()
 and logo_url ~ '^/images/brokers/[a-z0-9-]+[.](png|jpg|jpeg|webp|svg)$'
 )
);
-- Existing legacy permissive child policies may leak rows. Restrictive policies enforce the parent RLS.
drop policy if exists launch_initial30_parent on public.broker_regulations;
create policy launch_initial30_parent on public.broker_regulations as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=broker_regulations.broker_id and b.status='active' and not b.is_sample)
);
drop policy if exists launch_initial30_parent on public.broker_promotions;
create policy launch_initial30_parent on public.broker_promotions as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=broker_promotions.broker_id and b.status='active' and not b.is_sample)
);
drop policy if exists launch_initial30_parent on public.broker_profile_sources;
create policy launch_initial30_parent on public.broker_profile_sources as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=broker_profile_sources.broker_id and b.status='active' and not b.is_sample)
);
drop policy if exists launch_initial30_parent on public.ib_programs;
create policy launch_initial30_parent on public.ib_programs as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or exists(select 1 from public.brokers b where b.id=ib_programs.broker_id and b.status='active' and not b.is_sample)
);
drop policy if exists launch_initial30_parent on public.broker_reviews;
create policy launch_initial30_parent on public.broker_reviews as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or user_id=auth.uid() or exists(select 1 from public.brokers b where b.id=broker_reviews.broker_id and b.status='active' and not b.is_sample)
);
-- No status mutation or deletion. Anonymous visibility remains zero until approved profiles exist.
