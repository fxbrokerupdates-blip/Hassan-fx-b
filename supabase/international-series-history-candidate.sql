-- Isolated candidate: latest revisable observations, not live release results.
BEGIN;
CREATE TABLE IF NOT EXISTS public.international_series_history (
 series text NOT NULL CHECK(series IN ('V39079','EA21-HICP','D7G7','FIRMMCRTD','SNB-LZ')),
 period date NOT NULL,
 observed_value numeric NOT NULL CHECK(observed_value BETWEEN -100 AND 1000),
 observation_status text CHECK(length(observation_status)<=32),
 received_at timestamptz NOT NULL,
 PRIMARY KEY(series,period,received_at),
 CHECK(series NOT IN ('V39079','FIRMMCRTD','SNB-LZ') OR observed_value BETWEEN -10 AND 100),
 CHECK(series NOT IN ('EA21-HICP','D7G7') OR extract(day from period)=1)
);
ALTER TABLE public.international_series_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.international_series_history FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT ON public.international_series_history TO service_role;
GRANT SELECT ON public.international_series_history TO anon,authenticated;
DROP POLICY IF EXISTS international_series_read ON public.international_series_history;
CREATE POLICY international_series_read ON public.international_series_history FOR SELECT TO anon,authenticated USING(true);
CREATE OR REPLACE VIEW public.international_series_latest WITH(security_invoker=true) AS
 SELECT DISTINCT ON(series,period) series,period,observed_value,observation_status,received_at
 FROM public.international_series_history ORDER BY series,period,received_at DESC;
REVOKE ALL ON public.international_series_latest FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.international_series_latest TO anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.import_international_series(p_series text,p_received timestamptz,p_rows jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE n integer;
BEGIN
 IF p_series IS NULL OR p_series NOT IN ('V39079','EA21-HICP','D7G7','FIRMMCRTD','SNB-LZ') OR p_received IS NULL OR p_received>now()+interval '1 minute' OR p_received<now()-interval '5 minutes' OR p_rows IS NULL OR jsonb_typeof(p_rows)<>'array' OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid snapshot'; END IF;
 IF (SELECT count(DISTINCT e->>'period') FROM jsonb_array_elements(p_rows) e)<>jsonb_array_length(p_rows) THEN RAISE EXCEPTION 'Duplicate periods'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_rows) e WHERE e->>'period' IS NULL OR (p_series IN ('V39079','FIRMMCRTD','SNB-LZ') AND e->>'period' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') OR (p_series IN ('EA21-HICP','D7G7') AND e->>'period' !~ '^[0-9]{4}-(0[1-9]|1[0-2])$') OR jsonb_typeof(e->'value') IS DISTINCT FROM 'number' OR coalesce(jsonb_typeof(e->'status'),'missing') NOT IN ('string','null')) THEN RAISE EXCEPTION 'Invalid observation'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_rows) e WHERE (CASE WHEN p_series IN ('EA21-HICP','D7G7') THEN e->>'period'||'-01' ELSE e->>'period' END)::date>(p_received AT TIME ZONE 'UTC')::date) THEN RAISE EXCEPTION 'Future observation'; END IF;
 PERFORM pg_advisory_xact_lock(77821404);
 INSERT INTO public.international_series_history(series,period,observed_value,observation_status,received_at)
 SELECT p_series,r.period,r.value,r.status,p_received FROM
 (SELECT (CASE WHEN p_series IN ('EA21-HICP','D7G7') THEN e->>'period'||'-01' ELSE e->>'period' END)::date AS period,(e->>'value')::numeric AS value,e->>'status' AS status FROM jsonb_array_elements(p_rows) e) r
 WHERE NOT EXISTS(SELECT 1 FROM public.international_series_latest l WHERE l.series=p_series AND l.period=r.period AND (l.received_at>=p_received OR (l.observed_value=r.value AND l.observation_status IS NOT DISTINCT FROM r.status)))
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $$;
REVOKE ALL ON FUNCTION public.import_international_series(text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.import_international_series(text,timestamptz,jsonb) TO service_role;
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes)
VALUES('international_series_refresh','International economic series','Official Canadian, euro area, UK, Australian and Swiss observations; disabled pending acceptance',false,360)
ON CONFLICT(key) DO NOTHING;
COMMIT;
