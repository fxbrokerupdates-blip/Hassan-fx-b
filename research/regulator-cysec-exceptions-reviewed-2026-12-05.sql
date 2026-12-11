-- Reviewed original CySEC inventory; no production authorization.
BEGIN;
DO $review$
DECLARE v record; bid uuid; n integer;
BEGIN
 FOR v IN SELECT * FROM (VALUES ('forex-com','CySEC','StoneX Europe Ltd','400/21','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/90368/','verified','2026-12-05T04:28:24.997331+00:00'),
('fxgt','CySEC','GT Investment Services Ltd','382/20','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86307/','verified','2026-12-05T04:28:28.417846+00:00'),
('libertex','CySEC','Indication Investments Ltd','164/12','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37658/','verified','2026-12-05T04:28:38.467639+00:00'),
('plus500','CySEC','Plus500CY Ltd','250/14','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40631/','verified','2026-12-05T04:28:45.493372+00:00'),
('thinkmarkets','CySEC','TF Global Markets (Europe) Ltd','215/13','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37717/','verified','2026-12-05T04:28:55.166572+00:00')) AS t(slug,regulator,entity,licence,jurisdiction,url,status,checked) LOOP
 SELECT id INTO STRICT bid FROM brokers WHERE slug=v.slug AND NOT is_sample;
 SELECT count(*) INTO n FROM broker_regulations WHERE broker_id=bid AND lower(btrim(regulator))=lower(v.regulator) AND lower(btrim(jurisdiction))=lower(v.jurisdiction) AND lower(btrim(license_number))=lower(v.licence);
 IF n=0 THEN INSERT INTO broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,verification_url,status,verified_at) VALUES(bid,v.regulator,v.entity,v.licence,v.jurisdiction,v.url,v.status,v.checked::timestamptz);
 ELSIF n<>1 THEN RAISE EXCEPTION 'Duplicate existing licence: %',v.slug;
 END IF;
 IF (SELECT count(*) FROM broker_regulations WHERE broker_id=bid AND regulator=v.regulator AND jurisdiction=v.jurisdiction AND legal_entity=v.entity AND license_number=v.licence AND verification_url=v.url AND status=v.status AND verified_at IS NOT DISTINCT FROM v.checked::timestamptz)<>1 THEN RAISE EXCEPTION 'Existing exact status differs: %',v.slug; END IF;
 END LOOP;
 IF (SELECT count(*) FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug='squaredfinancial' AND r.regulator='CySEC' AND r.license_number='329/17' AND r.status='unverified' AND r.verified_at IS NULL)<>1 THEN RAISE EXCEPTION 'Existing renunciation must remain unverified'; END IF;
END $review$;
COMMIT;
