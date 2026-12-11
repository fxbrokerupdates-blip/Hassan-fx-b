-- Development / isolated replay: exact non-active disposition only. Preserve all other records.
BEGIN;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.broker_regulations r JOIN public.brokers b ON b.id=r.broker_id WHERE b.slug='multibank-group' AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity='MEX Australia PTY Ltd' AND r.license_number='F004403' AND r.jurisdiction='Dubai (DIFC), UAE' AND r.verification_url='https://www.dfsa.ae/alerts/clarification-regulatory-status-mex-australia-pty-ltd' AND r.status IN ('unverified','withdrawn') AND r.verified_at IS NULL)<>1 THEN RAISE EXCEPTION 'Unexpected DFSA record; review rather than overwrite'; END IF;
 UPDATE public.broker_regulations r SET status='withdrawn' FROM public.brokers b WHERE b.id=r.broker_id AND b.slug='multibank-group' AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity='MEX Australia PTY Ltd' AND r.license_number='F004403' AND r.jurisdiction='Dubai (DIFC), UAE' AND r.status='unverified';
END $$;
COMMIT;