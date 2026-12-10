-- Development acceptance only. Production requires verified recovery, quotas and identity.
BEGIN;
CREATE SCHEMA fx_calendar_transport;
REVOKE ALL ON SCHEMA fx_calendar_transport FROM PUBLIC, anon, authenticated, service_role;
CREATE EXTENSION http WITH SCHEMA fx_calendar_transport;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA fx_calendar_transport FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION fx_calendar_history.ingest_bea_gdp(p jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, fx_calendar_history
AS $fn$
DECLARE
  e jsonb; stamp timestamptz; generated timestamptz; health timestamptz;
  now_at timestamptz := clock_timestamp(); uri text; val text; parts text[];
  headline text[]; added integer := 0; n integer;
BEGIN
  IF p->>'schema' IS DISTINCT FROM '1' OR jsonb_typeof(p->'events') IS DISTINCT FROM 'array' OR octet_length(p::text)>2000000 THEN RAISE EXCEPTION 'Invalid calendar envelope'; END IF;
  IF jsonb_array_length(p->'events')>1000 THEN RAISE EXCEPTION 'Too many events'; END IF;
  generated := (p->>'generatedAt')::timestamptz;
  IF generated IS NULL OR abs(extract(epoch FROM now_at-generated))>1800 THEN RAISE EXCEPTION 'Stale calendar response'; END IF;
  IF p#>>'{sourceHealth,BEA-GDP,status}' IS DISTINCT FROM 'success' THEN RETURN 0; END IF;
  health := (p#>>'{sourceHealth,BEA-GDP,lastSuccess}')::timestamptz;
  IF health IS NULL OR abs(extract(epoch FROM now_at-health))>7200 THEN RETURN 0; END IF;
  FOR e IN SELECT value FROM jsonb_array_elements(p->'events') LOOP
    IF e->>'provider' IS DISTINCT FROM 'BEA' OR e->>'currency' IS DISTINCT FROM 'USD' OR e->>'cancelled' IS DISTINCT FROM 'false' OR e->>'scheduleUnconfirmed' IS DISTINCT FROM 'false' OR coalesce(e->>'secondary','false')<>'false' OR e#>>'{actual,metric}' IS DISTINCT FROM 'Real GDP, seasonally adjusted annual rate' THEN CONTINUE; END IF;
    headline := regexp_match(e->>'name','^GDP — Q([1-4]) (advance|second|third) estimate$');
    uri := e#>>'{actual,source}'; val := e#>>'{actual,value}';
    IF headline IS NULL OR uri IS NULL OR uri !~ '^https://www\.bea\.gov/news/[0-9]{4}/[a-z0-9-]+$' OR val IS NULL OR val !~ '^-?[0-9]{1,3}(\.[0-9]{1,3})?% annualized$' THEN CONTINUE; END IF;
    parts := regexp_match(uri,'([1-4])(?:st|nd|rd|th)-quarter-([0-9]{4})(?:-|$)');
    IF parts IS NULL OR parts[1]<>headline[1] OR uri !~ ('(^|-)'||headline[2]||'-estimate(-|$)') THEN CONTINUE; END IF;
    IF e->>'utc' IS NULL OR e->>'utc' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{3})?Z$' THEN CONTINUE; END IF;
    stamp := (e->>'utc')::timestamptz;
    IF stamp>now_at OR to_char(stamp AT TIME ZONE 'America/New_York','YYYY-MM-DD') IS DISTINCT FROM e->>'date' THEN CONTINUE; END IF;
    INSERT INTO fx_calendar_history.release_observation(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
    VALUES('BEA','USD','real-gdp-saar',parts[2]||'-Q'||parts[1],headline[2],stamp,now_at,'actual','Real GDP, seasonally adjusted annual rate',val,uri,'official_storage_authorized')
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS n=ROW_COUNT;
    added:=added+n;
  END LOOP;
  RETURN added;
END $fn$;
REVOKE ALL ON FUNCTION fx_calendar_history.ingest_bea_gdp(jsonb) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION fx_calendar_history.collect_bea_gdp()
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, fx_calendar_history, fx_calendar_transport
AS $fn$
DECLARE response fx_calendar_transport.http_response;
BEGIN
  PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
  PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
  SELECT * INTO response FROM fx_calendar_transport.http_get('https://fx-broker-calendar-api.vercel.app/api/calendar/public');
  IF response.status<>200 OR response.content IS NULL OR octet_length(response.content)>2000000 THEN RAISE EXCEPTION 'Calendar transport unavailable'; END IF;
  RETURN fx_calendar_history.ingest_bea_gdp(response.content::jsonb);
END $fn$;
REVOKE ALL ON FUNCTION fx_calendar_history.collect_bea_gdp() FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
