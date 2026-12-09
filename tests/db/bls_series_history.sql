BEGIN;
DO $$ BEGIN
 IF has_table_privilege('anon','public.bls_series_request_budget','SELECT') OR has_function_privilege('authenticated','public.reserve_bls_series_request()','EXECUTE') OR has_function_privilege('anon','public.import_bls_series_snapshot(text,timestamptz,text,jsonb)','EXECUTE') OR has_table_privilege('authenticated','public.bls_series_history','INSERT') THEN RAISE EXCEPTION 'Unexpected write access'; END IF;
 IF (SELECT enabled FROM public.scheduled_jobs WHERE key='bls_series_refresh') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Job unexpectedly activated'; END IF;
END $$;
SET LOCAL ROLE service_role;
DO $$ DECLARE u text:='https://api.bls.gov/publicAPI/v1/timeseries/data/LNS14000000'; BEGIN
 FOR i IN 1..10 LOOP IF NOT public.reserve_bls_series_request() THEN RAISE EXCEPTION 'Premature quota rejection'; END IF; END LOOP;
 IF public.reserve_bls_series_request() THEN RAISE EXCEPTION 'Quota bypass'; END IF;
 IF public.import_bls_series_snapshot('UNEMPLOYMENT',now()-interval '2 seconds',u,'[{"period":"2025-11","value":4,"preliminary":false}]')<>1 THEN RAISE EXCEPTION 'Initial observation missing'; END IF;
 IF public.import_bls_series_snapshot('UNEMPLOYMENT',now()-interval '1 second',u,'[{"period":"2025-11","value":4,"preliminary":false}]')<>0 THEN RAISE EXCEPTION 'Duplicate observation'; END IF;
 IF public.import_bls_series_snapshot('UNEMPLOYMENT',now(),u,'[{"period":"2025-11","value":4.1,"preliminary":false}]')<>1 THEN RAISE EXCEPTION 'Revision missing'; END IF;
 IF (SELECT count(*) FROM public.bls_series_history WHERE series='UNEMPLOYMENT')<>2 THEN RAISE EXCEPTION 'Revision history lost'; END IF;
 IF (SELECT observed_value FROM public.bls_series_latest WHERE series='UNEMPLOYMENT' AND period='2025-11-01')<>4.1 THEN RAISE EXCEPTION 'Latest value incorrect'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$ BEGIN IF (SELECT count(*) FROM public.bls_series_latest WHERE series='UNEMPLOYMENT')<>1 THEN RAISE EXCEPTION 'Public read failed'; END IF; END $$;
RESET ROLE;
ROLLBACK;
