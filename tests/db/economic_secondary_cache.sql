-- Roll back fixtures; no production data or external calls.
BEGIN;
DO $$ BEGIN
 IF has_table_privilege('anon','public.economic_secondary_cache','SELECT') OR has_table_privilege('authenticated','public.economic_secondary_cache','SELECT')
 OR has_function_privilege('anon','public.store_economic_secondary_cache(timestamptz,timestamptz,text,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','public.store_economic_secondary_cache(timestamptz,timestamptz,text,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Secondary provider cache exposed'; END IF;
 IF (SELECT enabled FROM public.scheduled_jobs WHERE key='economic_secondary_refresh') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Secondary job not disabled'; END IF;
END $$;
SET LOCAL ROLE service_role;
DO $$ BEGIN
 IF NOT public.store_economic_secondary_cache(now()-interval '1 minute',now()-interval '1 second','fixture-etag','[{"id":"fixture"}]'::jsonb) THEN RAISE EXCEPTION 'Initial write failed'; END IF;
 IF public.store_economic_secondary_cache(now()-interval '2 minutes',now(),'older','[]'::jsonb) THEN RAISE EXCEPTION 'Older snapshot overwrote newer cache'; END IF;
 IF (SELECT rows FROM public.economic_secondary_cache WHERE source='ShowMyTrades') IS DISTINCT FROM '[{"id":"fixture"}]'::jsonb THEN RAISE EXCEPTION 'Snapshot not preserved'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
