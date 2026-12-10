-- Candidate only. Apply through reviewed migration AFTER full private production backup
-- and independent restoration gate. Do not run automatically from this file.
BEGIN;
CREATE POLICY launch_parent_visibility_restrictive ON public.broker_regulations
AS RESTRICTIVE FOR SELECT TO anon, authenticated
USING (EXISTS (SELECT 1 FROM public.brokers b
  WHERE b.id=broker_regulations.broker_id AND b.status='active' AND NOT b.is_sample)
  OR public.has_permission('brokers.manage'));
CREATE POLICY launch_parent_visibility_restrictive ON public.broker_promotions
AS RESTRICTIVE FOR SELECT TO anon, authenticated
USING (EXISTS (SELECT 1 FROM public.brokers b
  WHERE b.id=broker_promotions.broker_id AND b.status='active' AND NOT b.is_sample)
  OR public.has_permission('brokers.manage'));
CREATE POLICY launch_parent_visibility_restrictive ON public.broker_reviews
AS RESTRICTIVE FOR SELECT TO anon, authenticated
USING (EXISTS (SELECT 1 FROM public.brokers b
  WHERE b.id=broker_reviews.broker_id AND b.status='active' AND NOT b.is_sample)
  OR public.has_permission('brokers.manage'));
-- Verify with SET LOCAL ROLE anon and authenticated test JWT; verify staff permissions separately.
-- Then RESET ROLE. Check counts for all five related tables and service-role APIs.
-- Default rollback is intentional. Reviewed release migration must explicitly commit.
ROLLBACK;
