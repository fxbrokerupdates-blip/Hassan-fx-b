-- Development official public read model only. No private archive, account data or third-party forecasts exposed.
BEGIN;
CREATE TABLE public.fx_calendar_official_bls_history (
 provider text NOT NULL CHECK(provider='BLS'), currency text NOT NULL CHECK(currency='USD'),
 series_key text NOT NULL CHECK(series_key IN ('us-cpi-mom','us-cpi-yoy','us-core-cpi-mom','us-core-cpi-yoy')),
 reference_period text NOT NULL CHECK(reference_period~'^[0-9]{4}-(0[1-9]|1[0-2])$'),
 release_stage text NOT NULL CHECK(release_stage='initial'),released_at timestamptz NOT NULL,observed_at timestamptz NOT NULL,
 value_kind text NOT NULL CHECK(value_kind IN ('actual','previous')),metric text NOT NULL CHECK(length(metric)<=160),
 value_text text NOT NULL CHECK(value_text~'^[+-]?[0-9]+([.][0-9]+)?%$'),source_url text NOT NULL CHECK(source_url~'^https://www[.]bls[.]gov/news[.]release/archives/cpi_[0-9]{8}[.]htm$'),
 CHECK(observed_at>=released_at),
 PRIMARY KEY(provider,currency,series_key,reference_period,release_stage,released_at,value_kind,metric,value_text,source_url)
);
ALTER TABLE public.fx_calendar_official_bls_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.fx_calendar_official_bls_history FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.fx_calendar_official_bls_history TO anon,authenticated,fx_calendar_bls_writer;
GRANT INSERT ON TABLE public.fx_calendar_official_bls_history TO fx_calendar_bls_writer;
CREATE POLICY official_bls_public_read ON public.fx_calendar_official_bls_history FOR SELECT TO anon,authenticated,fx_calendar_bls_writer USING(true);
CREATE POLICY official_bls_writer_insert ON public.fx_calendar_official_bls_history FOR INSERT TO fx_calendar_bls_writer WITH CHECK(provider='BLS' AND currency='USD');
CREATE FUNCTION fx_calendar_history.publish_bls_history() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history,public AS $$
DECLARE n integer;
BEGIN
 INSERT INTO public.fx_calendar_official_bls_history(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url)
 SELECT provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url
 FROM fx_calendar_history.release_observation
 WHERE provider='BLS' AND currency='USD' AND source_policy='official_storage_authorized' AND released_at<=clock_timestamp()
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;RETURN n;
END $$;
REVOKE ALL ON FUNCTION fx_calendar_history.publish_bls_history() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_history.publish_bls_history() TO fx_calendar_bls_writer;
COMMIT;
