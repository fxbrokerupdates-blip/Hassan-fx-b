-- Development-only exact CMA review; no production authorization.
BEGIN;
DO $review$
BEGIN
 IF (SELECT count(*) FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id
 WHERE b.slug='avatrade' AND NOT b.is_sample AND r.regulator='CMA' AND r.legal_entity='Ava Trade Kenya Limited' AND r.license_number='262' AND r.jurisdiction='Kenya' AND r.verification_url='https://licensees.cma.or.ke/licenses/5/?q=262')<>1 THEN RAISE EXCEPTION 'Expected one existing exact CMA record'; END IF;
 UPDATE broker_regulations r SET status='verified',verified_at='2026-12-05T03:38:37.751981Z' FROM brokers b
 WHERE b.id=r.broker_id AND b.slug='avatrade' AND NOT b.is_sample AND r.regulator='CMA' AND r.legal_entity='Ava Trade Kenya Limited' AND r.license_number='262' AND r.jurisdiction='Kenya' AND r.verification_url='https://licensees.cma.or.ke/licenses/5/?q=262' AND r.status='unverified' AND r.verified_at IS NULL;
 IF NOT EXISTS(SELECT 1 FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id
 WHERE b.slug='avatrade' AND NOT b.is_sample AND r.regulator='CMA' AND r.legal_entity='Ava Trade Kenya Limited' AND r.license_number='262' AND r.jurisdiction='Kenya' AND r.verification_url='https://licensees.cma.or.ke/licenses/5/?q=262' AND r.status='verified' AND r.verified_at='2026-12-05T03:38:37.751981Z') THEN RAISE EXCEPTION 'Unexpected existing status; no overwrite authorized'; END IF;
END $review$;
COMMIT;
