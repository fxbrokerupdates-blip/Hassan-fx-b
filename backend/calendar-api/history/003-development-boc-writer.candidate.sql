-- Development-only candidate. Production requires independent backup/restore, reviewed scheduler identity and release acceptance.
-- Bank of Canada attribution: https://www.bankofcanada.ca/terms/ ; original numerical data from the official target-rate table.
BEGIN;
CREATE FUNCTION fx_calendar_history.ingest_boc_policy(p jsonb, page text)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, fx_calendar_history
AS $fn$
DECLARE
  e jsonb; stamp timestamptz; generated timestamptz; now_at timestamptz := clock_timestamp();
  table_html text; item text[]; d date; v numeric; dates date[] := '{}'; vals numeric[] := '{}';
  i integer; idx integer; added integer := 0; n integer; k text; rate numeric;
  uri constant text := 'https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/';
BEGIN
  IF p->>'schema' IS DISTINCT FROM '1' OR jsonb_typeof(p->'events') IS DISTINCT FROM 'array' OR octet_length(p::text)>2000000 OR jsonb_array_length(p->'events')>1000 THEN RAISE EXCEPTION 'Invalid calendar envelope'; END IF;
  IF p->>'generatedAt' IS NULL THEN RAISE EXCEPTION 'Missing calendar time'; END IF;
  generated := (p->>'generatedAt')::timestamptz;
  IF abs(extract(epoch FROM now_at-generated))>1800 THEN RAISE EXCEPTION 'Stale calendar response'; END IF;
  IF page IS NULL OR octet_length(page)>2000000 OR cardinality(string_to_array(page,'id="target-table"'))<>2 THEN RAISE EXCEPTION 'Invalid policy table'; END IF;
  table_html:=split_part(split_part(page,'id="target-table"',2),'</table>',1);
  IF position('Target (%)' IN table_html)=0 OR position('Change (%)' IN table_html)=0 OR position('</tbody>' IN table_html)=0 THEN RAISE EXCEPTION 'Unexpected policy table headers'; END IF;
  FOR item IN SELECT regexp_matches(table_html,'<tr[^>]*>[[:space:]]*<th data-date="([0-9]{4}-[0-9]{2}-[0-9]{2})">[^<]+</th>[[:space:]]*<td>[[:space:]]*(-?[0-9]{1,3}(?:\.[0-9]{1,4})?)[[:space:]]*</td>[[:space:]]*<td>[^<]*</td>[[:space:]]*</tr>','gi') LOOP
    d:=item[1]::date; v:=item[2]::numeric;
    IF abs(v)>100 OR d=ANY(dates) OR (cardinality(dates)>0 AND d>=dates[cardinality(dates)]) THEN RAISE EXCEPTION 'Invalid or unsorted policy observation'; END IF;
    dates:=array_append(dates,d); vals:=array_append(vals,v);
  END LOOP;
  IF cardinality(dates)<2 OR cardinality(dates)>100 OR cardinality(string_to_array(table_html,'data-date="'))-1<>cardinality(dates) THEN RAISE EXCEPTION 'Incomplete policy table'; END IF;
  FOR e IN SELECT value FROM jsonb_array_elements(p->'events') LOOP
    IF e->>'provider' IS DISTINCT FROM 'Bank of Canada' OR e->>'currency' IS DISTINCT FROM 'CAD' OR e->>'name' IS DISTINCT FROM 'Bank of Canada interest rate announcement' OR e->>'cancelled' IS DISTINCT FROM 'false' OR e->>'scheduleUnconfirmed' IS DISTINCT FROM 'false' OR coalesce(e->>'secondary','false')<>'false' THEN CONTINUE; END IF;
    IF e->>'date' IS NULL OR e->>'date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR e->>'utc' IS NULL OR e->>'utc' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{3})?Z$' THEN CONTINUE; END IF;
    stamp:=(e->>'utc')::timestamptz;
    IF stamp>now_at OR to_char(stamp AT TIME ZONE 'America/Toronto','YYYY-MM-DD') IS DISTINCT FROM e->>'date' THEN CONTINUE; END IF;
    idx:=array_position(dates,(e->>'date')::date);
    IF idx IS NULL THEN CONTINUE; END IF;
    -- The independently retrieved official table supplies the number, not the secondary or cached API value.
    FOREACH k IN ARRAY ARRAY['actual','previous'] LOOP
      i:=idx+CASE WHEN k='previous' THEN 1 ELSE 0 END;
      IF i>cardinality(vals) THEN CONTINUE; END IF;
      rate:=vals[i];
      INSERT INTO fx_calendar_history.release_observation(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
      VALUES('Bank of Canada','CAD','overnight-rate-target',e->>'date','decision',stamp,now_at,k,'Announced target for overnight rate',to_char(rate,'FM990.00')||'%',uri,'official_storage_authorized')
      ON CONFLICT DO NOTHING;
      GET DIAGNOSTICS n=ROW_COUNT; added:=added+n;
    END LOOP;
  END LOOP;
  RETURN added;
END $fn$;
REVOKE ALL ON FUNCTION fx_calendar_history.ingest_boc_policy(jsonb,text) FROM PUBLIC, anon, authenticated, service_role;
CREATE FUNCTION fx_calendar_history.collect_boc_policy()
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, fx_calendar_history, fx_calendar_transport
AS $fn$
DECLARE calendar_resp fx_calendar_transport.http_response; policy_resp fx_calendar_transport.http_response;
BEGIN
  PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
  PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
  SELECT * INTO calendar_resp FROM fx_calendar_transport.http_get('https://fx-broker-calendar-api.vercel.app/api/calendar/public');
  IF calendar_resp.status<>200 OR calendar_resp.content IS NULL OR octet_length(calendar_resp.content)>2000000 THEN RAISE EXCEPTION 'Calendar transport unavailable'; END IF;
  SELECT * INTO policy_resp FROM fx_calendar_transport.http_get('https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/');
  IF policy_resp.status<>200 OR policy_resp.content IS NULL OR octet_length(policy_resp.content)>2000000 THEN RAISE EXCEPTION 'Official policy transport unavailable'; END IF;
  RETURN fx_calendar_history.ingest_boc_policy(calendar_resp.content::jsonb,policy_resp.content);
END $fn$;
REVOKE ALL ON FUNCTION fx_calendar_history.collect_boc_policy() FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
