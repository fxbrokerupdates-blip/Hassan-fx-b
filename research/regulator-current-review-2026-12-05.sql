-- Development-only reviewed evidence, 2026-12-05. Never apply to production without approval.
BEGIN;
DO $review$
DECLARE matches integer;
BEGIN
 SELECT count(*) INTO matches FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id
 WHERE b.slug='ig' AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity='IG Limited'
 AND r.license_number='F001780' AND r.jurisdiction='Dubai (DIFC), UAE'
 AND r.verification_url='https://www.dfsa.ae/public-register/firms/ig-limited';
 IF matches<>1 THEN RAISE EXCEPTION 'Expected exactly one IG entity record, found %',matches; END IF;
 UPDATE broker_regulations r SET status='verified',verified_at='2026-12-05T03:25:12.934529Z'
 FROM brokers b WHERE b.id=r.broker_id AND b.slug='ig' AND NOT b.is_sample
 AND r.regulator='DFSA' AND r.legal_entity='IG Limited' AND r.license_number='F001780'
 AND r.jurisdiction='Dubai (DIFC), UAE' AND r.verification_url='https://www.dfsa.ae/public-register/firms/ig-limited'
 AND r.status='unverified' AND r.verified_at IS NULL;
 IF NOT EXISTS (SELECT 1 FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id
 WHERE b.slug='ig' AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity='IG Limited'
 AND r.license_number='F001780' AND r.jurisdiction='Dubai (DIFC), UAE' AND r.status='verified'
 AND r.verification_url='https://www.dfsa.ae/public-register/firms/ig-limited'
 AND r.verified_at='2026-12-05T03:25:12.934529Z') THEN RAISE EXCEPTION 'Unexpected existing status; no overwrite authorized'; END IF;
 -- Renunciation examination is not a revocation determination or an active authorization.
 IF (SELECT count(*) FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id
 WHERE b.slug='squaredfinancial' AND NOT b.is_sample AND r.regulator='CySEC'
 AND r.legal_entity='Squared Financial (CY) Ltd' AND r.license_number='329/17' AND r.jurisdiction='Cyprus'
 AND r.verification_url='https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/'
 AND r.status='unverified' AND r.verified_at IS NULL)<>1 THEN RAISE EXCEPTION 'Unexpected Squared Financial record; review required'; END IF;
END $review$;
COMMIT;
