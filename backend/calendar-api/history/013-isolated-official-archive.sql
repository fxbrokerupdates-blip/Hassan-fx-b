-- Isolated project uunqgrxixpbahftmdigc ONLY. Never run on the main production database.
-- Public authorized official observations only. Private consensus stays in the private schema.
BEGIN;
CREATE ROLE fx_calendar_archive_writer NOLOGIN NOBYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT fx_calendar_archive_writer TO postgres;
CREATE SCHEMA fx_calendar_archive;
REVOKE ALL ON SCHEMA fx_calendar_archive FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA fx_calendar_archive,fx_calendar_transport TO fx_calendar_archive_writer;
GRANT EXECUTE ON FUNCTION fx_calendar_transport.http_get(varchar),fx_calendar_transport.http_set_curlopt(varchar,varchar) TO fx_calendar_archive_writer;
CREATE TABLE public.fx_calendar_official_archive(
 archive_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 provider text NOT NULL,currency text NOT NULL,series_key text NOT NULL CHECK(length(series_key) BETWEEN 1 AND 180),
 reference_period text NOT NULL CHECK(reference_period~'^[0-9]{4}(-([0-9]{2}(-[0-9]{2})?|Q[1-4]))?$'),
 release_stage text NOT NULL CHECK(release_stage IN ('initial','advance','second','third','revised','decision','final')),
 released_at timestamptz NOT NULL,observed_at timestamptz NOT NULL CHECK(observed_at>=released_at),
 value_kind text NOT NULL CHECK(value_kind IN ('actual','previous','revised_previous')),
 metric text NOT NULL CHECK(length(metric) BETWEEN 1 AND 240),
 value_text text NOT NULL CHECK(length(value_text)<=80 AND value_text~'^[+-]?[0-9]+(\.[0-9]+)?%( annualized)?$'),
 source_url text NOT NULL CHECK(length(source_url)<=1024),
 CHECK(CASE provider
 WHEN 'BEA' THEN currency='USD' AND source_url LIKE 'https://www.bea.gov/%'
 WHEN 'BLS' THEN currency='USD' AND source_url LIKE 'https://www.bls.gov/%'
 WHEN 'ONS' THEN currency='GBP' AND source_url LIKE 'https://www.ons.gov.uk/%'
 WHEN 'Eurostat' THEN currency='EUR' AND source_url LIKE 'https://ec.europa.eu/%'
 WHEN 'Reserve Bank of Australia' THEN currency='AUD' AND source_url LIKE 'https://www.rba.gov.au/%'
 WHEN 'Australian Bureau of Statistics' THEN currency='AUD' AND source_url LIKE 'https://www.abs.gov.au/%'
 WHEN 'Bank of Canada' THEN currency='CAD' AND source_url LIKE 'https://www.bankofcanada.ca/%'
 WHEN 'National Bureau of Statistics of China' THEN currency='CNY' AND source_url LIKE 'https://www.stats.gov.cn/%'
 ELSE false END),
 UNIQUE(provider,currency,series_key,reference_period,release_stage,released_at,value_kind,metric,value_text,source_url)
);
ALTER TABLE public.fx_calendar_official_archive ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fx_calendar_official_archive FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.fx_calendar_official_archive TO anon,authenticated,fx_calendar_archive_writer;
GRANT INSERT ON public.fx_calendar_official_archive TO fx_calendar_archive_writer;
GRANT USAGE ON SEQUENCE public.fx_calendar_official_archive_archive_id_seq TO fx_calendar_archive_writer;
CREATE POLICY official_archive_read ON public.fx_calendar_official_archive FOR SELECT TO anon,authenticated,fx_calendar_archive_writer USING(true);
CREATE POLICY official_archive_append ON public.fx_calendar_official_archive FOR INSERT TO fx_calendar_archive_writer WITH CHECK(released_at<=now() AND observed_at<=now()+interval '1 minute');
CREATE FUNCTION fx_calendar_archive.ingest(p jsonb) RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,public AS $$
DECLARE n integer; BEGIN
 IF p->>'schema' IS DISTINCT FROM '1' OR p->>'mode' IS DISTINCT FROM 'dated-official-archive-snapshot' OR jsonb_typeof(p->'rows') IS DISTINCT FROM 'array' OR jsonb_array_length(p->'rows') NOT BETWEEN 275 AND 25000 OR octet_length(p::text)>12000000 OR coalesce(p->>'asOf','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR (p->>'asOf')::date>current_date THEN RAISE EXCEPTION 'Invalid official archive'; END IF;
 PERFORM pg_advisory_xact_lock(96122117);
 INSERT INTO public.fx_calendar_official_archive(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url)
 SELECT provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url
 FROM jsonb_to_recordset(p->'rows') AS r(provider text,currency text,series_key text,reference_period text,release_stage text,released_at timestamptz,observed_at timestamptz,value_kind text,metric text,value_text text,source_url text)
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT; RETURN n;
END $$;
CREATE FUNCTION fx_calendar_archive.sync() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_archive,fx_calendar_transport AS $$
DECLARE r fx_calendar_transport.http_response; BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','10000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
 SELECT * INTO r FROM fx_calendar_transport.http_get('https://raw.githubusercontent.com/fxbrokerupdates-blip/Hassan-fx-b/calendar-official-archive-data/pages/calendar-history.json');
 IF r.status<>200 OR r.content IS NULL OR octet_length(r.content)>12000000 THEN RAISE EXCEPTION 'Official archive unavailable';END IF;
 RETURN fx_calendar_archive.ingest(r.content::jsonb);
END $$;
REVOKE ALL ON FUNCTION fx_calendar_archive.ingest(jsonb),fx_calendar_archive.sync() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_archive.ingest(jsonb),fx_calendar_archive.sync() TO fx_calendar_archive_writer;
ALTER TABLE public.fx_calendar_official_archive ADD COLUMN observation_origin text NOT NULL DEFAULT 'publisher_snapshot' CHECK(observation_origin IN ('publisher_snapshot','database_import'));
CREATE OR REPLACE FUNCTION fx_calendar_archive.ingest(p jsonb) RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,public AS $$
DECLARE n integer; BEGIN
 IF p->>'schema' IS DISTINCT FROM '1' OR p->>'mode' IS DISTINCT FROM 'dated-official-archive-snapshot' OR jsonb_typeof(p->'rows') IS DISTINCT FROM 'array' OR jsonb_array_length(p->'rows') NOT BETWEEN 275 AND 25000 OR octet_length(p::text)>12000000 OR coalesce(p->>'asOf','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR (p->>'asOf')::date>current_date THEN RAISE EXCEPTION 'Invalid official archive'; END IF;
 PERFORM pg_advisory_xact_lock(96122117);
 INSERT INTO public.fx_calendar_official_archive(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,observation_origin)
 SELECT provider,currency,series_key,reference_period,release_stage,released_at,coalesce(observed_at,clock_timestamp()),value_kind,metric,value_text,source_url,CASE WHEN observed_at IS NULL THEN 'database_import' ELSE 'publisher_snapshot' END
 FROM jsonb_to_recordset(p->'rows') AS r(provider text,currency text,series_key text,reference_period text,release_stage text,released_at timestamptz,observed_at timestamptz,value_kind text,metric text,value_text text,source_url text)
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT; RETURN n;
END $$;
COMMIT;
-- Existing data-collection cadence; not a notification or alert.
SELECT cron.schedule('fx-calendar-isolated-archive-30m','12,42 * * * *','BEGIN; SET LOCAL ROLE fx_calendar_archive_writer; SELECT fx_calendar_archive.sync(); COMMIT;') WHERE NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname='fx-calendar-isolated-archive-30m');
