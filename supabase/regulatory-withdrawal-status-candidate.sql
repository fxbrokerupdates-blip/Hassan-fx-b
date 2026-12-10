BEGIN;
-- A withdrawal is a non-active disposition, not revocation or licence expiry.
ALTER TABLE public.broker_regulations DROP CONSTRAINT IF EXISTS broker_regulations_status_check;
ALTER TABLE public.broker_regulations ADD CONSTRAINT broker_regulations_status_check CHECK(status IN ('verified','unverified','revoked','expired','withdrawn'));
COMMIT;