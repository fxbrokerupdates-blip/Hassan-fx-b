-- Reviewed original CySEC inventory; no production authorization.
BEGIN;
DO $review$
DECLARE v record; bid uuid; n integer;
BEGIN
 FOR v IN SELECT * FROM (VALUES ('atfx','CySEC','ATFX Global Markets (Cy) Ltd','285/15','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/76537/','verified','2026-12-05T04:19:15.460516+00:00'),
('capex','CySEC','Key Way Investments Ltd','292/16','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/77479/','verified','2026-12-05T04:19:14.674877+00:00'),
('capital-com','CySEC','Capital Com SV Investments Ltd','319/17','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42294/','verified','2026-12-05T04:19:27.094627+00:00'),
('cfi','CySEC','Credit Financier Invest (CFI) Ltd','179/12','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37696/','verified','2026-12-05T04:19:27.973301+00:00'),
('easymarkets','CySEC','Easy Forex Trading Ltd','079/07','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37685/','verified','2026-12-05T04:19:38.586748+00:00'),
('eightcap','CySEC','Eightcap EU Ltd','246/14','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40651/','verified','2026-12-05T04:19:39.116212+00:00'),
('exness','CySEC','Exness (Cy) Ltd','178/12','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37681/','verified','2026-12-05T04:19:49.409433+00:00'),
('finansero','CySEC','Global Trade CIF Ltd','190/13','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37572/','verified','2026-12-05T04:19:49.149759+00:00'),
('fp-markets','CySEC','First Prudential Markets Ltd','371/18','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/82198/','verified','2026-12-05T04:20:00.211086+00:00'),
('fusion-markets','CySEC','Fusion Markets EU Ltd','444/24','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/98248/','verified','2026-12-05T04:20:05.144111+00:00'),
('fxcc','CySEC','FX Central Clearing Ltd','121/10','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37673/','verified','2026-12-05T04:20:11.868458+00:00'),
('fxcm','CySEC','Stratos Europe Ltd','392/20','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/88692/','verified','2026-12-05T04:20:17.926802+00:00'),
('fxgrow','CySEC','Growell Capital Ltd','214/13','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37666/','verified','2026-12-05T04:20:23.285637+00:00'),
('fxpro','CySEC','FXPRO Financial Services Ltd','078/07','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37670/','verified','2026-12-05T04:20:33.096983+00:00'),
('hfm','CySEC','HF Markets (Europe) Ltd','183/12','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37662/','verified','2026-12-05T04:20:33.700260+00:00'),
('ic-markets','CySEC','IC Markets (EU) Ltd','362/18','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80418/','verified','2026-12-05T04:20:43.060785+00:00'),
('instaforex','CySEC','Instant Trading EU Ltd','266/15','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/71294/','verified','2026-12-05T04:20:45.451991+00:00'),
('ironfx','CySEC','Notesco Financial Services Ltd','125/10','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37655/','verified','2026-12-05T04:20:53.588538+00:00'),
('jfd','CySEC','JFD Group Ltd','150/11','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37654/','verified','2026-12-05T04:20:56.175015+00:00'),
('justmarkets','CySEC','JustMarkets Ltd','401/21','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/91036/','verified','2026-12-05T04:21:04.385460+00:00'),
('liteforex','CySEC','Liteforex (Europe) Ltd','093/08','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37642/','verified','2026-12-05T04:21:15.542977+00:00'),
('lmax-global','CySEC','LMAX Broker Europe Ltd','310/16','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/38465/','verified','2026-12-05T04:21:17.728015+00:00'),
('m4markets','CySEC','Harindale Ltd','301/16','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/79360/','verified','2026-12-05T04:21:26.143763+00:00'),
('markets-com','CySEC','Safecap Investments Ltd','092/08','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37601/','verified','2026-12-05T04:21:27.786133+00:00'),
('mitrade','CySEC','MiTrade EU Limited','438/23','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/96505/','verified','2026-12-05T04:21:36.256331+00:00'),
('multibank-group','CySEC','MEX Europe Ltd','430/23','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/94970/','verified','2026-12-05T04:21:35.971539+00:00'),
('octa','CySEC','Octa Markets Cyprus Ltd','372/18','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/81668/','verified','2026-12-05T04:21:46.721913+00:00'),
('oneroyal','CySEC','Royal Financial Trading (Cy) Ltd','312/16','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/38531/','verified','2026-12-05T04:21:47.154252+00:00'),
('oqtima','CySEC','Oqtima EU Ltd','406/21','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/91839/','verified','2026-12-05T04:21:56.435780+00:00'),
('orbex','CySEC','ORBEX Ltd','124/10','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37624/','unverified',NULL),
('pepperstone','CySEC','Pepperstone EU Limited','388/20','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/88151/','verified','2026-12-05T04:22:06.282759+00:00'),
('purple-trading','CySEC','L.F. Investment Ltd','271/15','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/72454/','verified','2026-12-05T04:22:17.379231+00:00'),
('scope-markets','CySEC','SM Capital Markets Ltd','339/17','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/45918/','verified','2026-12-05T04:22:17.422469+00:00'),
('skilling','CySEC','Skilling Ltd','357/18','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/79572/','verified','2026-12-05T04:22:27.100510+00:00'),
('swissquote','CySEC','Swissquote Capital Markets Limited','422/22','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/93739/','verified','2026-12-05T04:22:28.133076+00:00'),
('tickmill','CySEC','Tickmill Europe Ltd','278/15','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/74706/','verified','2026-12-05T04:22:38.533081+00:00'),
('trading-212','CySEC','Trading 212 Markets Ltd','398/21','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/89835/','verified','2026-12-05T04:22:49.023403+00:00'),
('trading-com','CySEC','Trading.Com Markets EU Limited','256/14','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/70555/','verified','2026-12-05T04:22:50.499881+00:00'),
('xm','CySEC','Trading Point of Financial Instruments Ltd','120/10','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37582/','verified','2026-12-05T04:22:59.501434+00:00'),
('xtb','CySEC','XTB Ltd','169/12','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37686/','verified','2026-12-05T04:23:02.532979+00:00')) AS t(slug,regulator,entity,licence,jurisdiction,url,status,checked) LOOP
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
