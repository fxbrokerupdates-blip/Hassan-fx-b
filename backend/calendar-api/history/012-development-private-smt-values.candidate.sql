-- Applied only in development. Private authorized numeric observations, not a public data feed.
-- Production activation requires independent database backup and restoration.
BEGIN;
CREATE TABLE fx_calendar_history.smt_value_observation (
 observation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 provider text NOT NULL DEFAULT 'ShowMyTrades' CHECK(provider='ShowMyTrades'),
 event_id text NOT NULL CHECK(length(event_id)<=200),
 series_key text NOT NULL CHECK(length(series_key)<=180),
 currency text NOT NULL CHECK(currency IN ('USD','EUR','GBP','JPY','CAD','AUD','CHF','NZD','CNY')),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 160),
 reference_period text CHECK(reference_period~'^[0-9]{4}-(0[1-9]|1[0-2])$'),
 scheduled_at timestamptz NOT NULL, observed_at timestamptz NOT NULL,source_generated_at timestamptz NOT NULL,
 value_kind text NOT NULL CHECK(value_kind IN ('actual','previous')),
 value_text text NOT NULL CHECK(length(value_text)<=64 AND value_text~'^[+-]?[$€£¥]?[0-9]+([.,][0-9]+)?[[:space:]]*[%KMBTkmbt]?$'),
 confidence text NOT NULL CHECK(confidence IN ('official','sources_agree')),
 source_policy text NOT NULL DEFAULT 'private_snapshot_authorized' CHECK(source_policy='private_snapshot_authorized'),
 CHECK(source_generated_at<=observed_at),
 CHECK(value_kind<>'actual' OR scheduled_at<=source_generated_at),
 UNIQUE(event_id,scheduled_at,value_kind,source_generated_at)
);
ALTER TABLE fx_calendar_history.smt_value_observation ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fx_calendar_history.smt_value_observation FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,INSERT ON fx_calendar_history.smt_value_observation TO fx_calendar_forecast_writer;
GRANT USAGE ON SEQUENCE fx_calendar_history.smt_value_observation_observation_id_seq TO fx_calendar_forecast_writer;
CREATE POLICY smt_value_writer_read ON fx_calendar_history.smt_value_observation FOR SELECT TO fx_calendar_forecast_writer USING(provider='ShowMyTrades');
CREATE POLICY smt_value_writer_append ON fx_calendar_history.smt_value_observation FOR INSERT TO fx_calendar_forecast_writer WITH CHECK(provider='ShowMyTrades' AND source_policy='private_snapshot_authorized');
CREATE FUNCTION fx_calendar_history.ingest_smt_values(p jsonb) RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history AS $$
DECLARE e jsonb; seen_at timestamptz:=clock_timestamp(); generated timestamptz; stamp timestamptz; eid text; series text; k text; val text; last_val text; last_generated timestamptz; ref text; n integer; added integer:=0;
BEGIN
 IF jsonb_typeof(p->'events') IS DISTINCT FROM 'array' OR octet_length(p::text)>2000000 OR jsonb_array_length(p->'events')>1000 OR p->>'generated_at' IS NULL THEN RAISE EXCEPTION 'Invalid calendar response';END IF;
 generated:=(p->>'generated_at')::timestamptz;
 IF generated<seen_at-interval '20 minutes' OR generated>seen_at THEN RAISE EXCEPTION 'Stale calendar response';END IF;
 PERFORM pg_advisory_xact_lock(96122116);
 FOR e IN SELECT value FROM jsonb_array_elements(p->'events') LOOP
  IF e->>'status' IS DISTINCT FROM 'scheduled' OR coalesce(e->>'confidence','') NOT IN ('official','sources_agree') OR coalesce(e->>'currency','') NOT IN ('USD','EUR','GBP','JPY','CAD','AUD','CHF','NZD','CNY') OR coalesce(e->>'impact','') NOT IN ('high','medium','low') THEN CONTINUE;END IF;
  eid:=e->>'id';series:=split_part(eid,'.',1);ref:=nullif(e->>'period','');
  IF eid IS NULL OR length(eid)>200 OR eid !~ '^[a-z0-9-]+[.][0-9]{8}T[0-9]{4}$' OR length(series)>180 OR split_part(series,'-',1)<>lower(e->>'currency') OR coalesce(e->>'time','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' OR coalesce(length(e->>'title'),0) NOT BETWEEN 1 AND 160 OR (ref IS NOT NULL AND ref!~'^[0-9]{4}-(0[1-9]|1[0-2])$') THEN CONTINUE;END IF;
  BEGIN stamp:=(e->>'time')::timestamptz; EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN CONTINUE;END;
  IF stamp<seen_at-interval '7 hours' OR stamp>seen_at+interval '31 days' OR split_part(eid,'.',2)<>to_char(stamp AT TIME ZONE 'UTC','YYYYMMDD"T"HH24MI') OR coalesce(e->>'ts','') !~ '^[0-9]{10}$' OR (e->>'ts')::bigint<>extract(epoch from stamp) THEN CONTINUE;END IF;
  FOREACH k IN ARRAY ARRAY['actual','previous'] LOOP
   IF k='actual' AND stamp>generated THEN CONTINUE;END IF;
   val:=nullif(btrim(e->>k),'');IF val IS NULL OR length(val)>64 OR val!~'^[+-]?[$€£¥]?[0-9]+([.,][0-9]+)?[[:space:]]*[%KMBTkmbt]?$' THEN CONTINUE;END IF;
   SELECT o.value_text,o.source_generated_at INTO last_val,last_generated FROM fx_calendar_history.smt_value_observation o WHERE o.event_id=eid AND o.scheduled_at=stamp AND o.value_kind=k ORDER BY o.observed_at DESC,o.observation_id DESC LIMIT 1;
   IF FOUND AND (generated<=last_generated OR val=last_val) THEN CONTINUE;END IF;
   INSERT INTO fx_calendar_history.smt_value_observation(event_id,series_key,currency,title,reference_period,scheduled_at,observed_at,source_generated_at,value_kind,value_text,confidence)
   VALUES(eid,series,e->>'currency',e->>'title',ref,stamp,seen_at,generated,k,val,e->>'confidence') ON CONFLICT DO NOTHING;
   GET DIAGNOSTICS n=ROW_COUNT;added:=added+n;
  END LOOP;
 END LOOP;
 RETURN added;
END $$;
REVOKE ALL ON FUNCTION fx_calendar_history.ingest_smt_values(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_history.ingest_smt_values(jsonb) TO fx_calendar_forecast_writer;
CREATE OR REPLACE FUNCTION fx_calendar_history.collect_smt_forecast() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history,fx_calendar_transport AS $$
DECLARE r fx_calendar_transport.http_response; f integer; v integer;
BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
 SELECT * INTO r FROM fx_calendar_transport.http_get('https://showmytrades.com/api/public/calendar/v1?impact=all&days=30&format=json');
 IF r.status<>200 OR r.content IS NULL OR octet_length(r.content)>2000000 THEN RAISE EXCEPTION 'Calendar transport unavailable';END IF;
 f:=fx_calendar_history.ingest_smt_forecast(r.content::jsonb);
 v:=fx_calendar_history.ingest_smt_values(r.content::jsonb);
 RETURN f+v;
END $$;
COMMIT;
