-- Corrected original international 30-broker launch boundary; supersedes Asia-focused shortlist. Candidate only; apply after production backup/restore and release acceptance.
-- All 100 rows retained. Existing approval timestamp must be set only after exact snapshot review.
drop policy if exists launch_initial30_brokers on public.brokers;
create policy launch_initial30_brokers on public.brokers as restrictive for select to anon,authenticated using (
 public.has_permission('brokers.manage') or (
 status='active' and not is_sample and slug in ('admirals', 'avatrade', 'axi', 'blackbull', 'cmc-markets', 'eightcap', 'etoro', 'exness', 'fbs', 'forex-com', 'fp-markets', 'fusion-markets', 'fxcm', 'fxpro', 'fxtm', 'go-markets', 'hfm', 'ic-markets', 'ig', 'interactive-brokers', 'justmarkets', 'oanda', 'pepperstone', 'plus500', 'saxo', 'swissquote', 'tickmill', 'vantage', 'xm', 'xtb')
 and last_verified_at is not null and isfinite(last_verified_at) and last_verified_at<=now()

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
-- Owner permits text-only name tiles when logo publication rights are unavailable.
-- Logo safety is enforced by a separately reviewed local asset allowlist in the frontend, not by a non-null URL.
-- last_verified_at remains the release approval, NOT editorial review.
-- No status mutation or deletion. Anonymous visibility remains zero until approved profiles exist.
