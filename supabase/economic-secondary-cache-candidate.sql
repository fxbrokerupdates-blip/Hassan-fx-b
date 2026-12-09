-- Isolated candidate only. No production activation. Raw provider cache must
-- never be exposed as a public calendar API (provider's redistribution terms).
BEGIN;
CREATE TABLE IF NOT EXISTS public.economic_secondary_cache (
 source text PRIMARY KEY CHECK(source='ShowMyTrades'),
 generated_at timestamptz NOT NULL,
 received_at timestamptz NOT NULL,
 checked_at timestamptz NOT NULL DEFAULT now(),
 etag text CHECK(length(etag)<=512),
 rows jsonb NOT NULL CHECK(jsonb_typeof(rows)='array' AND jsonb_array_length(rows)<=3000 AND octet_length(rows::text)<=4000000),
 CHECK(generated_at<=received_at+interval '1 minute' AND generated_at>=received_at-interval '30 minutes')
);
ALTER TABLE public.economic_secondary_cache ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.economic_secondary_cache FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT,UPDATE ON public.economic_secondary_cache TO service_role;
CREATE OR REPLACE FUNCTION public.store_economic_secondary_cache(p_generated timestamptz,p_received timestamptz,p_etag text,p_rows jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE changed integer;
BEGIN
 IF p_generated IS NULL OR p_received IS NULL OR p_received>now()+interval '1 minute' OR p_received<now()-interval '5 minutes'
 OR p_rows IS NULL OR jsonb_typeof(p_rows)<>'array' OR jsonb_array_length(p_rows)>3000
 THEN RAISE EXCEPTION 'Invalid secondary calendar snapshot'; END IF;
 INSERT INTO public.economic_secondary_cache(source,generated_at,received_at,etag,rows)
 VALUES('ShowMyTrades',p_generated,p_received,p_etag,p_rows)
 ON CONFLICT(source) DO UPDATE SET generated_at=excluded.generated_at,received_at=excluded.received_at,
 etag=excluded.etag,rows=excluded.rows,checked_at=now()
 WHERE excluded.generated_at>=economic_secondary_cache.generated_at
 AND excluded.received_at>economic_secondary_cache.received_at;
 GET DIAGNOSTICS changed=ROW_COUNT;
 RETURN changed=1;
END $$;
REVOKE ALL ON FUNCTION public.store_economic_secondary_cache(timestamptz,timestamptz,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.store_economic_secondary_cache(timestamptz,timestamptz,text,jsonb) TO service_role;
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes)
VALUES('economic_secondary_refresh','Secondary economic calendar','Free cached calendar, disabled until live transport and isolated acceptance',false,15)
ON CONFLICT(key) DO NOTHING;
COMMIT;
