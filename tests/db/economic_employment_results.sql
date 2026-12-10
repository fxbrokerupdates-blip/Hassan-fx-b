BEGIN;
DO $$ BEGIN
 IF has_table_privilege('anon','public.economic_employment_releases','INSERT') OR has_table_privilege('service_role','public.economic_employment_releases','UPDATE') OR has_table_privilege('service_role','public.economic_employment_releases','DELETE') THEN RAISE EXCEPTION 'Release archive is not immutable'; END IF;
 IF (SELECT enabled FROM public.scheduled_jobs WHERE key='economic_employment_release') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Collector activated prematurely'; END IF;
END $$;
SET LOCAL ROLE service_role;
INSERT INTO public.economic_employment_releases(release_date,reference_period,scheduled_utc,observed_at,payrolls,previous_payrolls,revised_previous,unemployment,source_url) VALUES('2025-11-07','2025-10-01','2025-11-07T13:30:00Z','2025-11-07T13:30:01Z',123000,100000,99000,4.2,'https://www.bls.gov/news.release/archives/empsit_11072025.htm');
DO $$ BEGIN
 BEGIN
 INSERT INTO public.economic_employment_releases(release_date,reference_period,scheduled_utc,observed_at,payrolls,source_url) VALUES('2025-12-05','2025-11-01','2025-12-05T13:30:00Z','2025-12-05T13:29:00Z',1000,'https://www.bls.gov/news.release/archives/empsit_12052025.htm');
 RAISE EXCEPTION 'Premature result accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$ BEGIN IF (SELECT count(*) FROM public.economic_employment_releases)<>1 THEN RAISE EXCEPTION 'Public result read failed'; END IF; END $$;
RESET ROLE;
ROLLBACK;
