BEGIN;
DO $$ BEGIN
 IF has_table_privilege('anon','public.economic_calendar_version','UPDATE') OR has_table_privilege('authenticated','public.economic_calendar_version','INSERT') OR has_function_privilege('anon','public.bump_economic_calendar_version()','EXECUTE') THEN RAISE EXCEPTION 'Public write privilege'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='economic_calendar_version') THEN RAISE EXCEPTION 'Missing publication'; END IF;
END $$;
SET LOCAL ROLE service_role;
DO $$ DECLARE before bigint; BEGIN
 SELECT version INTO before FROM public.economic_calendar_version WHERE id=1;
 INSERT INTO public.bls_series_history(series,period,observed_value,preliminary,received_at,source_url) VALUES('UNEMPLOYMENT','2025-08-01',4.2,false,now(),'https://api.bls.gov/publicAPI/v1/timeseries/data/LNS14000000'),('UNEMPLOYMENT','2025-09-01',4.1,false,now(),'https://api.bls.gov/publicAPI/v1/timeseries/data/LNS14000000');
 IF (SELECT version FROM public.economic_calendar_version WHERE id=1)<>before+1 THEN RAISE EXCEPTION 'Expected single signal per insert statement'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$ BEGIN IF (SELECT count(*) FROM public.economic_calendar_version)<>1 THEN RAISE EXCEPTION 'Public signal read failed'; END IF; END $$;
RESET ROLE;
ROLLBACK;
