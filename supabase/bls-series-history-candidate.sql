-- Isolated candidate; do not activate on production without acceptance.
BEGIN;
CREATE TABLE IF NOT EXISTS public.bls_series_request_budget (
 requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 id uuid PRIMARY KEY DEFAULT gen_random_uuid()
);
ALTER TABLE public.bls_series_request_budget ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bls_series_request_budget FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT,DELETE ON public.bls_series_request_budget TO service_role;
CREATE INDEX IF NOT EXISTS bls_series_request_budget_time ON public.bls_series_request_budget(requested_at);
CREATE OR REPLACE FUNCTION public.reserve_bls_series_request()
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 PERFORM pg_advisory_xact_lock(77821402);
 DELETE FROM public.bls_series_request_budget WHERE requested_at<clock_timestamp()-interval '24 hours';
 IF (SELECT count(*) FROM public.bls_series_request_budget)>=10 THEN RETURN false; END IF;
 INSERT INTO public.bls_series_request_budget DEFAULT VALUES;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.reserve_bls_series_request() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_bls_series_request() TO service_role;

CREATE TABLE IF NOT EXISTS public.bls_series_history (
 series text NOT NULL CHECK(series IN ('CPI','CORE_CPI','PPI','PAYROLLS','UNEMPLOYMENT')),
 period date NOT NULL CHECK(extract(day from period)=1),
 observed_value numeric NOT NULL CHECK(observed_value>=0 AND observed_value<1000000000),
 preliminary boolean NOT NULL,
 received_at timestamptz NOT NULL,
 source_url text NOT NULL,
 PRIMARY KEY(series,period,received_at),
 CHECK(series<>'UNEMPLOYMENT' OR observed_value<=100),
 CHECK(source_url='https://api.bls.gov/publicAPI/v1/timeseries/data/'||CASE series WHEN 'CPI' THEN 'CUUR0000SA0' WHEN 'CORE_CPI' THEN 'CUUR0000SA0L1E' WHEN 'PPI' THEN 'WPUFD4' WHEN 'PAYROLLS' THEN 'CES0000000001' WHEN 'UNEMPLOYMENT' THEN 'LNS14000000' END)
);
ALTER TABLE public.bls_series_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bls_series_history FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT ON public.bls_series_history TO service_role;
GRANT SELECT ON public.bls_series_history TO anon,authenticated;
DROP POLICY IF EXISTS bls_series_history_read ON public.bls_series_history;
CREATE POLICY bls_series_history_read ON public.bls_series_history FOR SELECT TO anon,authenticated USING(true);
CREATE OR REPLACE VIEW public.bls_series_latest WITH(security_invoker=true) AS
 SELECT DISTINCT ON(series,period) series,period,observed_value,preliminary,received_at,source_url
 FROM public.bls_series_history ORDER BY series,period,received_at DESC;
REVOKE ALL ON public.bls_series_latest FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.bls_series_latest TO anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.import_bls_series_snapshot(p_series text,p_received timestamptz,p_url text,p_rows jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE n integer;
BEGIN
 IF p_series IS NULL OR p_received IS NULL OR p_received>now()+interval '1 minute' OR p_received<now()-interval '5 minutes' OR p_rows IS NULL OR jsonb_typeof(p_rows)<>'array' OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Invalid BLS snapshot'; END IF;
 IF (SELECT count(DISTINCT e->>'period') FROM jsonb_array_elements(p_rows) e)<>jsonb_array_length(p_rows) THEN RAISE EXCEPTION 'Duplicate BLS periods'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_rows) e WHERE e->>'period' IS NULL OR e->>'period' !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' OR e->>'period'>to_char(p_received AT TIME ZONE 'UTC','YYYY-MM') OR jsonb_typeof(e->'value') IS DISTINCT FROM 'number' OR jsonb_typeof(e->'preliminary') IS DISTINCT FROM 'boolean') THEN RAISE EXCEPTION 'Invalid BLS observation'; END IF;
 PERFORM pg_advisory_xact_lock(77821403);
 INSERT INTO public.bls_series_history(series,period,observed_value,preliminary,received_at,source_url)
 SELECT p_series,(e->>'period'||'-01')::date,(e->>'value')::numeric,(e->>'preliminary')::boolean,p_received,p_url
 FROM jsonb_array_elements(p_rows) e
 WHERE NOT EXISTS(SELECT 1 FROM public.bls_series_latest l WHERE l.series=p_series AND l.period=(e->>'period'||'-01')::date AND (l.received_at>=p_received OR (l.observed_value=(e->>'value')::numeric AND l.preliminary=(e->>'preliminary')::boolean)))
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $$;
REVOKE ALL ON FUNCTION public.import_bls_series_snapshot(text,timestamptz,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.import_bls_series_snapshot(text,timestamptz,text,jsonb) TO service_role;
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes)
VALUES('bls_series_refresh','BLS historical series refresh','Latest revisable official observations; disabled pending isolated acceptance',false,720)
ON CONFLICT(key) DO NOTHING;
COMMIT;
