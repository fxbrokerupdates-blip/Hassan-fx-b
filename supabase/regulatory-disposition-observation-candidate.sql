BEGIN;
-- Keep official authorization status and observed disposition separate: a
-- retrieved register entry/notice may lag, and an observation is not an approval.
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS observed_disposition text;
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS disposition_observed_on date;
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS disposition_effective_on date;
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS disposition_evidence_kind text;
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS disposition_source text;
ALTER TABLE public.broker_regulations ADD COLUMN IF NOT EXISTS disposition_summary text;
ALTER TABLE public.broker_regulations DROP CONSTRAINT IF EXISTS broker_regulations_disposition_evidence_check;
ALTER TABLE public.broker_regulations ADD CONSTRAINT broker_regulations_disposition_evidence_check CHECK(
 (observed_disposition IS NULL AND disposition_observed_on IS NULL AND disposition_effective_on IS NULL AND disposition_evidence_kind IS NULL AND disposition_source IS NULL AND disposition_summary IS NULL)
 OR (observed_disposition IS NOT NULL AND disposition_evidence_kind IS NOT NULL AND disposition_source IS NOT NULL AND disposition_summary IS NOT NULL AND observed_disposition IN ('active','restricted','suspended','withdrawn','revoked','expired','renunciation_review','unverified') AND disposition_observed_on IS NOT NULL
 AND (disposition_effective_on IS NULL OR disposition_effective_on<=disposition_observed_on)
 AND disposition_evidence_kind IN ('indexed_register','indexed_notice','direct_register','official_notice')
 AND disposition_source ~ '^https://' AND char_length(btrim(disposition_summary)) BETWEEN 1 AND 2000)
);
COMMIT;