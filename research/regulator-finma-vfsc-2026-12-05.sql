-- Development-only exact source review; no numbered badge for non-licence identifiers.
BEGIN;
DO $review$
DECLARE bid uuid; did uuid;
BEGIN
 SELECT id INTO STRICT bid FROM public.brokers WHERE slug='d-prime' AND NOT is_sample;
 SELECT id INTO STRICT did FROM public.brokers WHERE slug='dukascopy' AND NOT is_sample;
 IF (SELECT count(*) FROM public.broker_regulations WHERE broker_id=bid AND regulator='FCA' AND jurisdiction='United Kingdom' AND legal_entity='D Prime Vanuatu Limited' AND license_number IS NULL AND status='unverified' AND verified_at IS NULL AND verification_url='https://www.fca.org.uk/news-warnings-glossary/d')<>1 THEN RAISE EXCEPTION 'UK warning must remain unchanged'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.broker_regulations WHERE broker_id=bid AND regulator='VFSC' AND jurisdiction='Vanuatu') THEN
 INSERT INTO public.broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url,verified_at) VALUES(bid,'VFSC','D Prime Vanuatu Limited',NULL,'Vanuatu','unverified','https://www.vfsc.vu/financial-dealers-licensee-list/',NULL);
 END IF;
 IF (SELECT count(*) FROM public.broker_regulations WHERE broker_id=bid AND regulator='VFSC' AND jurisdiction='Vanuatu')<>1 OR (SELECT count(*) FROM public.broker_regulations WHERE broker_id=bid AND regulator='VFSC' AND jurisdiction='Vanuatu' AND legal_entity='D Prime Vanuatu Limited' AND license_number IS NULL AND status='unverified' AND verified_at IS NULL AND verification_url='https://www.vfsc.vu/financial-dealers-licensee-list/')<>1 THEN RAISE EXCEPTION 'Unexpected VFSC identity'; END IF;
 IF (SELECT count(*) FROM public.broker_regulations WHERE broker_id=did AND regulator='FINMA' AND jurisdiction='Switzerland' AND legal_entity='Dukascopy Bank SA' AND license_number IS NULL AND status='unverified' AND verified_at IS NULL AND verification_url IN ('https://www.finma.ch/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?la=de','https://www.finma.ch/fr/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?hash=BFE26CE88A3155CBEF75798253490020&sc_lang=fr'))<>1 THEN RAISE EXCEPTION 'Unexpected FINMA identity'; END IF;
 UPDATE public.broker_regulations SET verification_url='https://www.finma.ch/fr/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?hash=BFE26CE88A3155CBEF75798253490020&sc_lang=fr' WHERE broker_id=did AND regulator='FINMA' AND jurisdiction='Switzerland' AND legal_entity='Dukascopy Bank SA' AND license_number IS NULL AND status='unverified' AND verified_at IS NULL AND verification_url='https://www.finma.ch/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?la=de';
END $review$;
COMMIT;
