-- Restore missing original inventory identities into development or disposable acceptance only.
-- Every record remains unverified, with no date implying active authorization.
BEGIN;
DO $review$
DECLARE v record; bid uuid; n integer;
BEGIN
 FOR v IN SELECT * FROM (VALUES
('activtrades','FCA','ActivTrades Plc','434413','United Kingdom','https://www.fca.org.uk/news/warnings/robo-investor-clone-fca-authorised-firm-clone-fca-authorised-firm'),
('charles-schwab','CFTC','Charles Schwab Futures and Forex LLC',NULL,'United States','https://www.cftc.gov/sites/default/files/2026-11/01%20-%20FCM%20Webpage%20Update%20-%20September%202026.pdf'),
('d-prime','FCA','D Prime Vanuatu Limited',NULL,'United Kingdom','https://www.fca.org.uk/news-warnings-glossary/d'),
('dukascopy','FINMA','Dukascopy Bank SA',NULL,'Switzerland','https://www.finma.ch/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?la=de'),
('equiti','FCA','Equiti Capital UK Limited','528328','United Kingdom','https://www.fca.org.uk/news/warnings/fx-digital-fx-digitalcom-clone-fca-authorised-firm'),
('fbs','FSA','FBS Trading (Seychelles) Ltd',NULL,'Seychelles','https://fsaseychelles.sc/regulated-entities/capital-markets'),
('hantec-markets','FCA','Hantec Markets Limited','502635','United Kingdom','https://www.fca.org.uk/news/warnings/live-forex-times-clone-fca-authorised-firm'),
('hycm','FCA','HYCM Capital Markets (UK) Limited','186171','United Kingdom','https://www.fca.org.uk/news/warnings/hycmcapitalmarkets-clone-fca-authorised-firm'),
('moneta-markets','FSA','Moneta Markets Ltd',NULL,'Seychelles','https://fsaseychelles.sc/regulated-entities/capital-markets'),
('pu-prime','FSA','PU Prime Limited',NULL,'Seychelles','https://fsaseychelles.sc/regulated-entities/capital-markets'),
('spreadex','FCA','Spreadex Limited','190941','United Kingdom','https://www.fca.org.uk/news/warnings/spreadex-ukcom-clone-fca-authorised-firm'),
('tastyfx','CFTC','tastyfx LLC',NULL,'United States','https://www.cftc.gov/sites/default/files/2026-11/01%20-%20FCM%20Webpage%20Update%20-%20September%202026.pdf'),
('tmgm','FSA','Trademax Global Markets (SE) Limited',NULL,'Seychelles','https://fsaseychelles.sc/regulated-entities/capital-markets'),
('trade-nation','FCA','Trade Nation Financial UK Ltd','525164','United Kingdom','https://www.fca.org.uk/news/warnings/tradenauscom-tradenationfxscom-pctradenationfxcc-clone-fca-authorised-firm'),
('trive','MFSA','Trive Financial Services Europe Limited',NULL,'Malta','https://www.mfsa.mt/publication/regulatory-action-against-trive-financial-services-europe-limited-the-company/')) AS t(slug,regulator,entity,licence,jurisdiction,url) LOOP
 SELECT id INTO STRICT bid FROM public.brokers WHERE slug=v.slug AND NOT is_sample;
 SELECT count(*) INTO n FROM public.broker_regulations WHERE broker_id=bid AND regulator=v.regulator AND jurisdiction=v.jurisdiction AND (license_number IS NOT DISTINCT FROM v.licence);
 IF n=0 THEN INSERT INTO public.broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,verification_url,status,verified_at) VALUES(bid,v.regulator,v.entity,v.licence,v.jurisdiction,v.url,'unverified',NULL);
 ELSIF n<>1 THEN RAISE EXCEPTION 'Ambiguous regulatory identity: %',v.slug; END IF;
 IF (SELECT count(*) FROM public.broker_regulations WHERE broker_id=bid AND regulator=v.regulator AND jurisdiction=v.jurisdiction AND legal_entity=v.entity AND license_number IS NOT DISTINCT FROM v.licence AND verification_url=v.url AND status='unverified' AND verified_at IS NULL)<>1 THEN RAISE EXCEPTION 'Existing record differs: %',v.slug; END IF;
 END LOOP;
END $review$;
COMMIT;
