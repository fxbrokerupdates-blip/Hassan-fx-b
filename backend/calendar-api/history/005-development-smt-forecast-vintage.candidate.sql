-- Applied and tested on fxbrokerupdates-development only, 2026-12-11.
-- Requires existing private history and HTTP transport schemas. Do not apply to production before backup/restore and storage gate.
-- Source terms: https://showmytrades.com/docs/api/economic-calendar (product storage permitted, standalone public API prohibited).
BEGIN;
CREATE ROLE fx_calendar_forecast_writer NOLOGIN NOBYPASSRLS;
GRANT fx_calendar_forecast_writer TO postgres;
GRANT USAGE ON SCHEMA fx_calendar_history,fx_calendar_transport TO fx_calendar_forecast_writer;
GRANT EXECUTE ON FUNCTION fx_calendar_transport.http_get(character varying),fx_calendar_transport.http_set_curlopt(character varying,character varying) TO fx_calendar_forecast_writer;

CREATE TABLE fx_calendar_history.forecast_observation (
 observation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 provider text NOT NULL DEFAULT 'ShowMyTrades' CHECK(provider='ShowMyTrades'),
 event_id text NOT NULL CHECK(length(event_id) BETWEEN 1 AND 200),
 series_key text NOT NULL CHECK(length(series_key) BETWEEN 1 AND 180),
 currency text NOT NULL CHECK(currency IN ('USD','EUR','GBP','JPY','CAD','AUD','CHF','NZD','CNY')),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 160),
 reference_period text CHECK(length(reference_period)<=40),
 scheduled_at timestamptz NOT NULL,
 observed_at timestamptz NOT NULL,
 source_generated_at timestamptz NOT NULL,
 forecast text CHECK(length(forecast)<=64),
 source_policy text NOT NULL DEFAULT 'product_storage_authorized' CHECK(source_policy='product_storage_authorized'),
 CHECK(observed_at<scheduled_at AND source_generated_at<=observed_at+interval '5 seconds'),
 UNIQUE(provider,event_id,scheduled_at,source_generated_at)
);
CREATE INDEX forecast_latest_idx ON fx_calendar_history.forecast_observation(provider,event_id,scheduled_at,observed_at DESC,observation_id DESC);
ALTER TABLE fx_calendar_history.forecast_observation ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fx_calendar_history.forecast_observation FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE fx_calendar_history.forecast_observation_observation_id_seq FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT ON fx_calendar_history.forecast_observation TO fx_calendar_forecast_writer;
GRANT USAGE ON SEQUENCE fx_calendar_history.forecast_observation_observation_id_seq TO fx_calendar_forecast_writer;
CREATE POLICY forecast_writer_read ON fx_calendar_history.forecast_observation FOR SELECT TO fx_calendar_forecast_writer USING(true);
CREATE POLICY forecast_writer_append ON fx_calendar_history.forecast_observation FOR INSERT TO fx_calendar_forecast_writer WITH CHECK(provider='ShowMyTrades' AND observed_at<scheduled_at);
CREATE FUNCTION fx_calendar_history.ingest_smt_forecast(p jsonb) RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history AS $$
DECLARE e jsonb; seen_at timestamptz:=clock_timestamp(); generated timestamptz; stamp timestamptz; eid text; series text; f text; old_f text; old_generated timestamptz; k integer; added integer:=0;
BEGIN
 IF jsonb_typeof(p->'events') IS DISTINCT FROM 'array' OR octet_length(p::text)>2000000 OR jsonb_array_length(p->'events')>1000 OR p->>'generated_at' IS NULL THEN RAISE EXCEPTION 'Invalid calendar response'; END IF;
 generated:=(p->>'generated_at')::timestamptz;
 IF generated<seen_at-interval '20 minutes' OR generated>seen_at+interval '5 seconds' THEN RAISE EXCEPTION 'Stale calendar response'; END IF;
 PERFORM pg_advisory_xact_lock(96122115);
 FOR e IN SELECT value FROM jsonb_array_elements(p->'events') LOOP
  IF e->>'status' IS DISTINCT FROM 'scheduled' OR coalesce(e->>'actual','')<>'' OR e->>'currency' IS NULL OR e->>'currency' NOT IN ('USD','EUR','GBP','JPY','CAD','AUD','CHF','NZD','CNY') THEN CONTINUE; END IF;
  eid:=e->>'id';
  IF eid IS NULL OR length(eid)>200 OR eid !~ '^[a-z0-9-]+[.][0-9]{8}T[0-9]{4}$' OR e->>'time' IS NULL OR e->>'time' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' OR coalesce(length(e->>'title'),0) NOT BETWEEN 1 AND 160 OR length(coalesce(e->>'period',''))>40 THEN CONTINUE; END IF;
  stamp:=(e->>'time')::timestamptz;
  IF stamp<=seen_at OR stamp>seen_at+interval '31 days' OR split_part(eid,'.',2)<>to_char(stamp AT TIME ZONE 'UTC','YYYYMMDD"T"HH24MI') THEN CONTINUE; END IF;
  series:=split_part(eid,'.',1);
  IF length(series)>180 OR split_part(series,'-',1)<>lower(e->>'currency') THEN CONTINUE; END IF;
  f:=nullif(btrim(e->>'forecast'),'');
  IF f IS NOT NULL AND (length(f)>64 OR f !~ '^[+-]?[0-9]+([.,][0-9]+)?[[:space:]]*[%KMBTkmbt]?$') THEN CONTINUE; END IF;
  SELECT o.forecast,o.source_generated_at INTO old_f,old_generated FROM fx_calendar_history.forecast_observation o WHERE o.provider='ShowMyTrades' AND o.event_id=eid AND o.scheduled_at=stamp ORDER BY o.observed_at DESC,o.observation_id DESC LIMIT 1;
  IF FOUND THEN
   IF generated<=old_generated OR f IS NOT DISTINCT FROM old_f THEN CONTINUE; END IF;
  ELSIF f IS NULL THEN CONTINUE; END IF;
  INSERT INTO fx_calendar_history.forecast_observation(event_id,series_key,currency,title,reference_period,scheduled_at,observed_at,source_generated_at,forecast)
  VALUES(eid,series,e->>'currency',e->>'title',nullif(e->>'period',''),stamp,seen_at,generated,f) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS k=ROW_COUNT;added:=added+k;
 END LOOP;
 RETURN added;
END $$;
CREATE FUNCTION fx_calendar_history.collect_smt_forecast() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history,fx_calendar_transport AS $$
DECLARE r fx_calendar_transport.http_response;
BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
 SELECT * INTO r FROM fx_calendar_transport.http_get('https://showmytrades.com/api/public/calendar/v1?days=30');
 IF r.status<>200 OR r.content IS NULL OR octet_length(r.content)>2000000 THEN RAISE EXCEPTION 'Calendar transport unavailable'; END IF;
 RETURN fx_calendar_history.ingest_smt_forecast(r.content::jsonb);
END $$;
REVOKE ALL ON FUNCTION fx_calendar_history.ingest_smt_forecast(jsonb),fx_calendar_history.collect_smt_forecast() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_history.ingest_smt_forecast(jsonb),fx_calendar_history.collect_smt_forecast() TO fx_calendar_forecast_writer;

COMMIT;
