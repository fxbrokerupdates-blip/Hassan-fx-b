-- Applied to development only. Official policy-rate read model, no private data.
BEGIN;
CREATE ROLE fx_calendar_boc_writer NOLOGIN NOBYPASSRLS;
GRANT fx_calendar_boc_writer TO postgres;
GRANT USAGE ON SCHEMA fx_calendar_history,fx_calendar_transport TO fx_calendar_boc_writer;
GRANT EXECUTE ON FUNCTION fx_calendar_transport.http_get(character varying),fx_calendar_transport.http_set_curlopt(character varying,character varying),fx_calendar_history.collect_boc_policy(),fx_calendar_history.ingest_boc_policy(jsonb,text) TO fx_calendar_boc_writer;
GRANT SELECT,INSERT ON fx_calendar_history.release_observation TO fx_calendar_boc_writer;
GRANT USAGE ON SEQUENCE fx_calendar_history.release_observation_observation_id_seq TO fx_calendar_boc_writer;
CREATE POLICY boc_writer_read ON fx_calendar_history.release_observation FOR SELECT TO fx_calendar_boc_writer USING(provider='Bank of Canada' AND currency='CAD');
CREATE POLICY boc_writer_append ON fx_calendar_history.release_observation FOR INSERT TO fx_calendar_boc_writer WITH CHECK(provider='Bank of Canada' AND currency='CAD' AND series_key='overnight-rate-target' AND value_kind IN ('actual','previous') AND metric='Announced target for overnight rate' AND source_policy='official_storage_authorized' AND source_url='https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/');
CREATE TABLE public.fx_calendar_official_boc_history (
 provider text NOT NULL CHECK(provider='Bank of Canada'),currency text NOT NULL CHECK(currency='CAD'),series_key text NOT NULL CHECK(series_key='overnight-rate-target'),
 reference_period text NOT NULL CHECK(reference_period~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),release_stage text NOT NULL CHECK(release_stage='decision'),released_at timestamptz NOT NULL,observed_at timestamptz NOT NULL,
 value_kind text NOT NULL CHECK(value_kind IN ('actual','previous')),metric text NOT NULL CHECK(metric='Announced target for overnight rate'),value_text text NOT NULL CHECK(value_text~'^[+-]?[0-9]+([.][0-9]+)?%$'),
 source_url text NOT NULL CHECK(source_url='https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/'),
 CHECK(observed_at>=released_at),
 PRIMARY KEY(provider,currency,series_key,reference_period,release_stage,released_at,value_kind,metric,value_text,source_url)
);
ALTER TABLE public.fx_calendar_official_boc_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.fx_calendar_official_boc_history FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.fx_calendar_official_boc_history TO anon,authenticated,fx_calendar_boc_writer;
GRANT INSERT ON TABLE public.fx_calendar_official_boc_history TO fx_calendar_boc_writer;
CREATE POLICY official_boc_public_read ON public.fx_calendar_official_boc_history FOR SELECT TO anon,authenticated,fx_calendar_boc_writer USING(true);
CREATE POLICY official_boc_writer_insert ON public.fx_calendar_official_boc_history FOR INSERT TO fx_calendar_boc_writer WITH CHECK(provider='Bank of Canada' AND currency='CAD');
CREATE FUNCTION fx_calendar_history.publish_boc_history() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history,public AS $$
DECLARE n integer;
BEGIN
 INSERT INTO public.fx_calendar_official_boc_history(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url)
 SELECT provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url
 FROM fx_calendar_history.release_observation WHERE provider='Bank of Canada' AND currency='CAD' AND source_policy='official_storage_authorized' AND released_at<=clock_timestamp() AND source_url='https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/'
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;RETURN n;
END $$;
REVOKE ALL ON FUNCTION fx_calendar_history.publish_boc_history() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_history.publish_boc_history() TO fx_calendar_boc_writer;
COMMIT;
