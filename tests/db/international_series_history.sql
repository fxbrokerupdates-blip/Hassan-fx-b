BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.import_international_series(text,timestamptz,jsonb)','EXECUTE') OR has_table_privilege('authenticated','public.international_series_history','INSERT') THEN RAISE EXCEPTION 'Unexpected public write'; END IF;
 IF (SELECT enabled FROM public.scheduled_jobs WHERE key='international_series_refresh') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Unexpected job activation'; END IF;
END $$;
SET LOCAL ROLE service_role;
DO $$ BEGIN
 IF public.import_international_series('EA21-HICP',now()-interval '2 seconds','[{"period":"2025-11","value":2.1,"status":"e"}]')<>1 THEN RAISE EXCEPTION 'Initial insert failed'; END IF;
 IF public.import_international_series('EA21-HICP',now()-interval '1 second','[{"period":"2025-11","value":2.1,"status":"e"}]')<>0 THEN RAISE EXCEPTION 'Duplicate insert'; END IF;
 IF public.import_international_series('EA21-HICP',now(),'[{"period":"2025-11","value":2.1,"status":null}]')<>1 THEN RAISE EXCEPTION 'Status revision lost'; END IF;
 IF public.import_international_series('V39079',now(),'[{"period":"2025-11-03","value":2.5,"status":null}]')<>1 THEN RAISE EXCEPTION 'Daily rate insert failed'; END IF;
 IF public.import_international_series('D7G7',now(),'[{"period":"2025-11","value":3.1,"status":null}]')<>1 THEN RAISE EXCEPTION 'UK CPI insert failed'; END IF;
 IF public.import_international_series('FIRMMCRTD',now(),'[{"period":"2025-11-03","value":4.35,"status":null}]')<>1 THEN RAISE EXCEPTION 'RBA target insert failed'; END IF;
 IF public.import_international_series('SNB-LZ',now(),'[{"period":"2025-11-03","value":0,"status":null}]')<>1 THEN RAISE EXCEPTION 'SNB zero-rate insert failed'; END IF;
 IF (SELECT count(*) FROM public.international_series_history WHERE series='EA21-HICP')<>2 THEN RAISE EXCEPTION 'History lost'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$ BEGIN IF (SELECT count(*) FROM public.international_series_latest)<>5 THEN RAISE EXCEPTION 'Latest view failed'; END IF; END $$;
RESET ROLE;
ROLLBACK;
