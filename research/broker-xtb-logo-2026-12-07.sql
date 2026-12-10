-- Official press-office downloadable logo only; no full-profile approval.
BEGIN;
DO $logo$
BEGIN
 IF (SELECT count(*) FROM public.brokers WHERE slug='xtb' AND NOT is_sample AND last_verified_at IS NULL AND (logo_url IS NULL OR logo_url='/images/brokers/xtb.png'))<>1 THEN RAISE EXCEPTION 'XTB logo mapping changed'; END IF;
 UPDATE public.brokers SET logo_url='/images/brokers/xtb.png' WHERE slug='xtb' AND NOT is_sample AND last_verified_at IS NULL AND logo_url IS NULL;
END;
$logo$;
COMMIT;