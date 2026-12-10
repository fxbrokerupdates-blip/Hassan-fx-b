-- Development-only reviewed DFSA evidence, 2026-12-05. No production authorization.
BEGIN;
DO $review$
DECLARE rec record; n integer;
BEGIN
 FOR rec IN SELECT * FROM (VALUES ('amana','Amana Financial Services (Dubai) Limited','F003269','https://www.dfsa.ae/public-register/firms/amana-financial-services-dubai-limited','2026-12-05T03:32:20.626108+00:00'::timestamptz),
('axi','AxiCorp Financial Services Pty Ltd','F003742','https://www.dfsa.ae/public-register/firms/axicorp-financial-services-pty-ltd','2026-12-05T03:32:22.518214+00:00'::timestamptz),
('cmc-markets','CMC Markets Middle East Limited','F002740','https://www.dfsa.ae/public-register/firms/cmc-markets-middle-east-limited','2026-12-05T03:32:26.730161+00:00'::timestamptz)) AS v(slug,entity,licence,url,checked) LOOP
  SELECT count(*) INTO n FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug=rec.slug AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity=rec.entity AND r.license_number=rec.licence AND r.jurisdiction='Dubai (DIFC), UAE' AND r.verification_url=rec.url;
  IF n<>1 THEN RAISE EXCEPTION 'Expected exactly one matching DFSA record for %, found %',rec.slug,n; END IF;
  UPDATE broker_regulations r SET status='verified',verified_at=rec.checked FROM brokers b WHERE b.id=r.broker_id AND b.slug=rec.slug AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity=rec.entity AND r.license_number=rec.licence AND r.jurisdiction='Dubai (DIFC), UAE' AND r.verification_url=rec.url AND r.status='unverified' AND r.verified_at IS NULL;
  IF NOT EXISTS(SELECT 1 FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug=rec.slug AND NOT b.is_sample AND r.regulator='DFSA' AND r.legal_entity=rec.entity AND r.license_number=rec.licence AND r.jurisdiction='Dubai (DIFC), UAE' AND r.verification_url=rec.url AND r.status='verified' AND r.verified_at=rec.checked) THEN RAISE EXCEPTION 'Existing status not authorized for overwrite: %',rec.slug; END IF;
 END LOOP;
END $review$;
COMMIT;
