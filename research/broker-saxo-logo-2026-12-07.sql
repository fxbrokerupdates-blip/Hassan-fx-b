-- Publisher-supplied digital press asset; not a full profile approval.
BEGIN;
DO $logo$
BEGIN
 IF (SELECT count(*) FROM public.brokers WHERE slug='saxo' AND NOT is_sample AND last_verified_at IS NULL AND (logo_url IS NULL OR logo_url='/images/brokers/saxo.png'))<>1 THEN RAISE EXCEPTION 'Saxo logo mapping changed'; END IF;
 UPDATE public.brokers SET logo_url='/images/brokers/saxo.png' WHERE slug='saxo' AND NOT is_sample AND last_verified_at IS NULL AND logo_url IS NULL;
END;
$logo$;
COMMIT;