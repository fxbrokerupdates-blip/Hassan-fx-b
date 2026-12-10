-- Reviewed 17 exact CySEC entities from run 47474547094, development only.
BEGIN;
DO $review$
DECLARE v record; n integer;
BEGIN
 FOR v IN SELECT * FROM (VALUES ('admirals','Admirals Europe Ltd','201/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37716','2026-12-05T03:41:04.254799+00:00'),
('colmex-pro','Colmex Pro Ltd','123/10','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37695/','2026-12-05T03:41:03.068515+00:00'),
('errante','Notely Trading Ltd','383/20','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86468/','2026-12-05T03:41:08.858684+00:00'),
('etoro','Etoro (Europe) Ltd','109/10','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/','2026-12-05T03:41:16.431459+00:00'),
('finpros','Finquotes Financial (Cyprus) Ltd','418/22','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/94428/','2026-12-05T03:41:13.000441+00:00'),
('fortrade','Fortrade Cyprus Ltd','385/20','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86639/','2026-12-05T03:41:17.426218+00:00'),
('fxglobe','FXGLOBE Ltd','205/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37672/','2026-12-05T03:41:19.685816+00:00'),
('fxopen','FXOpen EU Ltd','194/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37576/','2026-12-05T03:41:20.611147+00:00'),
('gbe-brokers','GBE Brokers Ltd','240/14','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40644/','2026-12-05T03:41:22.079717+00:00'),
('go-markets','GO Markets Ltd','322/17','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42449/','2026-12-05T03:41:25.036209+00:00'),
('iforex','ICFD Ltd','143/11','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37660/','2026-12-05T03:41:30.744676+00:00'),
('ingot-brokers','Ingot Brokers Europe Ltd','462/25','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/101696/','2026-12-05T03:41:28.006760+00:00'),
('key-to-trading','Kleis EU Ltd','436/23','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/95736/','2026-12-05T03:41:31.800704+00:00'),
('lirunex','Lirunex Ltd','338/17','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/44669/','2026-12-05T03:41:40.641166+00:00'),
('naga','Naga Markets Europe Ltd','204/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37704/','2026-12-05T03:41:40.354956+00:00'),
('oexn','OEXN Limited','423/22','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/93856/','2026-12-05T03:41:48.547664+00:00'),
('xtrend','Rynat Trading Ltd','303/16','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80163/','2026-12-05T03:41:58.152501+00:00')) AS t(slug,entity,licence,url,checked) LOOP
 SELECT count(*) INTO n FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug=v.slug AND NOT b.is_sample AND r.regulator='CySEC' AND r.jurisdiction='Cyprus' AND r.legal_entity=v.entity AND r.license_number=v.licence AND r.verification_url=v.url;
 IF n<>1 THEN RAISE EXCEPTION 'Expected exact existing identity: %',v.slug; END IF;
 UPDATE broker_regulations r SET status='verified',verified_at=v.checked::timestamptz FROM brokers b WHERE b.id=r.broker_id AND b.slug=v.slug AND NOT b.is_sample AND r.regulator='CySEC' AND r.jurisdiction='Cyprus' AND r.legal_entity=v.entity AND r.license_number=v.licence AND r.verification_url=v.url AND r.status='unverified' AND r.verified_at IS NULL;
 IF NOT EXISTS(SELECT 1 FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug=v.slug AND NOT b.is_sample AND r.regulator='CySEC' AND r.jurisdiction='Cyprus' AND r.legal_entity=v.entity AND r.license_number=v.licence AND r.verification_url=v.url AND r.status='verified' AND r.verified_at=v.checked::timestamptz) THEN RAISE EXCEPTION 'Unexpected status: %',v.slug; END IF;
 END LOOP;
 IF (SELECT count(*) FROM broker_regulations r JOIN brokers b ON b.id=r.broker_id WHERE b.slug='squaredfinancial' AND r.regulator='CySEC' AND r.legal_entity='Squared Financial (CY) Ltd' AND r.license_number='329/17' AND r.status='unverified' AND r.verified_at IS NULL)<>1 THEN RAISE EXCEPTION 'Renunciation record must remain unverified'; END IF;
END $review$;
COMMIT;
