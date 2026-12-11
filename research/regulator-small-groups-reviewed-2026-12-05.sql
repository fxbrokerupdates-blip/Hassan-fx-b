-- Exact reviewed official group records, development only.
BEGIN;
DO $review$
DECLARE v record; bid uuid; n integer;
BEGIN
 FOR v IN SELECT * FROM (VALUES ('anzo-capital','CMA','ANZO CAPITAL LIMITED','219','Kenya','https://licensees.cma.or.ke/licenses/5/?q=219','verified','2026-12-05T04:19:51.303412+00:00'),
('fxpesa','CMA','EGM Securities Limited','107','Kenya','https://licensees.cma.or.ke/licenses/5/?q=107','verified','2026-12-05T04:19:52.866954+00:00'),
('windsor-brokers','CMA','Windsor Markets Kenya Limited','156','Kenya','https://licensees.cma.or.ke/licenses/5/?q=156','verified','2026-12-05T04:19:54.440815+00:00'),
('multibank-group','DFSA','MEX Australia PTY Ltd','F004403','Dubai (DIFC), UAE','https://www.dfsa.ae/alerts/clarification-regulatory-status-mex-australia-pty-ltd','unverified',NULL),
('interactive-brokers','MAS','Interactive Brokers Singapore Pte. Ltd.',NULL,'Singapore','https://eservices.mas.gov.sg/fid/institution/detail/230005-INTERACTIVE-BROKERS-SINGAPORE-PTE-LTD','unverified',NULL),
('oanda','MAS','OANDA Asia Pacific Pte. Ltd.',NULL,'Singapore','https://eservices.mas.gov.sg/fid/institution/detail/1792-OANDA-Asia-Pacific-Pte-Ltd','unverified',NULL),
('phillip-nova','MAS','Phillip Nova Pte. Ltd.',NULL,'Singapore','https://eservices.mas.gov.sg/fid/institution/detail/387-PHILLIP-NOVA-PTE-LTD','unverified',NULL),
('saxo','MAS','Saxo Capital Markets Pte. Ltd.',NULL,'Singapore','https://eservices.mas.gov.sg/fid/institution/detail/1553-SAXO-CAPITAL-MARKETS-PTE-LTD','unverified',NULL)) AS t(slug,regulator,entity,licence,jurisdiction,url,status,checked) LOOP
 SELECT id INTO STRICT bid FROM brokers WHERE slug=v.slug AND NOT is_sample;
 SELECT count(*) INTO n FROM broker_regulations WHERE broker_id=bid AND regulator=v.regulator AND jurisdiction=v.jurisdiction AND (license_number IS NOT DISTINCT FROM v.licence OR (v.licence IS NULL AND legal_entity=v.entity));
 IF n=0 THEN INSERT INTO broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,verification_url,status,verified_at) VALUES(bid,v.regulator,v.entity,v.licence,v.jurisdiction,v.url,v.status,v.checked::timestamptz);
 ELSIF n<>1 THEN RAISE EXCEPTION 'Duplicate existing regulatory identity: %',v.slug;
 END IF;
 IF (SELECT count(*) FROM broker_regulations WHERE broker_id=bid AND regulator=v.regulator AND jurisdiction=v.jurisdiction AND legal_entity=v.entity AND license_number IS NOT DISTINCT FROM v.licence AND verification_url=v.url AND status=v.status AND verified_at IS NOT DISTINCT FROM v.checked::timestamptz)<>1 THEN RAISE EXCEPTION 'Existing record differs: %',v.slug; END IF;
 END LOOP;
END $review$;
COMMIT;
