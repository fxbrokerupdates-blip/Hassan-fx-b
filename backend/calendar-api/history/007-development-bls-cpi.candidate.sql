-- Applied to development only; source public-domain BLS original releases. Production activation remains gated.
BEGIN;
CREATE ROLE fx_calendar_bls_writer NOLOGIN NOBYPASSRLS;
GRANT fx_calendar_bls_writer TO postgres;
GRANT USAGE ON SCHEMA fx_calendar_history,fx_calendar_transport TO fx_calendar_bls_writer;
GRANT EXECUTE ON FUNCTION fx_calendar_transport.http_get(character varying),fx_calendar_transport.http_set_curlopt(character varying,character varying) TO fx_calendar_bls_writer;
GRANT SELECT,INSERT ON fx_calendar_history.release_observation TO fx_calendar_bls_writer;
GRANT USAGE ON SEQUENCE fx_calendar_history.release_observation_observation_id_seq TO fx_calendar_bls_writer;
CREATE POLICY bls_writer_read ON fx_calendar_history.release_observation FOR SELECT TO fx_calendar_bls_writer USING(provider='BLS' AND currency='USD');
CREATE POLICY bls_writer_append ON fx_calendar_history.release_observation FOR INSERT TO fx_calendar_bls_writer WITH CHECK(provider='BLS' AND currency='USD' AND series_key IN ('us-cpi-mom','us-cpi-yoy','us-core-cpi-mom','us-core-cpi-yoy') AND value_kind IN ('actual','previous') AND source_policy='official_storage_authorized' AND source_url ~ '^https://www[.]bls[.]gov/news[.]release/archives/cpi_[0-9]{8}[.]htm$');
CREATE FUNCTION fx_calendar_history.ingest_bls_cpi(page text,release_date date,release_at timestamptz) RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history AS $$
DECLARE txt text; heading text[]; m text[]; summary text; reference text; mon text; prior_mon text; refdate date; metric_name text; series_name text; value_num numeric; uri text; kind text; ix integer; added integer:=0; n integer; published text; months text[]:=ARRAY['January','February','March','April','May','June','July','August','September','October','November','December']; 
BEGIN
 IF page IS NULL OR octet_length(page)>2000000 OR release_at>clock_timestamp() OR release_at AT TIME ZONE 'America/New_York'<>release_date+time '08:30:00' THEN RAISE EXCEPTION 'Wrong original release';END IF;
 txt:=regexp_replace(replace(regexp_replace(page,'<[^>]+>',' ','g'),'&nbsp;',' '),'[[:space:]]+',' ','g');
 published:=months[extract(month from release_date)::int]||' '||extract(day from release_date)::int||', '||extract(year from release_date)::int;
 IF position(published||' USDL-' in txt)=0 THEN RAISE EXCEPTION 'Wrong publication date';END IF;
 heading:=regexp_match(txt,'CONSUMER PRICE INDEX[[:space:]]*-[[:space:]]*([A-Z]+) ([0-9]{4})');
 IF heading IS NULL THEN RAISE EXCEPTION 'Missing exact CPI period';END IF;
 ix:=array_position(months,initcap(lower(heading[1])));IF ix IS NULL THEN RAISE EXCEPTION 'Invalid CPI reference';END IF;
 refdate:=make_date(heading[2]::int,ix,1);
 IF refdate>release_date OR refdate<date_trunc('month',release_date)-interval '3 months' THEN RAISE EXCEPTION 'Implausible CPI period';END IF;
 reference:=to_char(refdate,'YYYY-MM');mon:=months[ix];prior_mon:=months[CASE WHEN ix=1 THEN 12 ELSE ix-1 END];
 summary:=split_part(substring(txt from position('CONSUMER PRICE INDEX - '||heading[1]||' '||heading[2] in txt) for 2600),'Table A.',1);
 uri:='https://www.bls.gov/news.release/archives/cpi_'||to_char(release_date,'MMDDYYYY')||'.htm';
 FOR series_name,metric_name,kind,m IN
 SELECT * FROM (VALUES
 ('us-cpi-mom','CPI-U all items, seasonally adjusted monthly change','actual',regexp_match(summary,'The Consumer Price Index for All Urban Consumers [(]CPI-U[)] (increased|decreased|rose|fell) ([0-9]+(?:[.][0-9]+)?) percent on a seasonally adjusted basis in '||mon,'i')),
 ('us-cpi-mom','CPI-U all items, seasonally adjusted monthly change','previous',regexp_match(summary,'The Consumer Price Index for All Urban Consumers [(]CPI-U[)] (?:increased|decreased|rose|fell) [0-9]+(?:[.][0-9]+)? percent on a seasonally adjusted basis in '||mon||' after (rising|falling|increasing|decreasing) ([0-9]+(?:[.][0-9]+)?) percent in '||prior_mon,'i')),
 ('us-cpi-yoy','CPI-U all items, unadjusted annual change','actual',regexp_match(summary,'Over the last 12 months, the all items index (increased|decreased|rose|fell) ([0-9]+(?:[.][0-9]+)?) percent before seasonal adjustment','i')),
 ('us-core-cpi-mom','CPI-U less food and energy, seasonally adjusted monthly change','actual',regexp_match(summary,'The index for all items less food and energy (increased|decreased|rose|fell) ([0-9]+(?:[.][0-9]+)?) percent in '||mon,'i')),
 ('us-core-cpi-mom','CPI-U less food and energy, seasonally adjusted monthly change','previous',regexp_match(summary,'The index for all items less food and energy (?:increased|decreased|rose|fell) [0-9]+(?:[.][0-9]+)? percent in '||mon||' after (rising|falling|increasing|decreasing) ([0-9]+(?:[.][0-9]+)?) percent in each of the preceding [1-9] months','i')),
 ('us-core-cpi-yoy','CPI-U less food and energy, unadjusted annual change','actual',regexp_match(summary,'The all items less food and energy index (increased|decreased|rose|fell) ([0-9]+(?:[.][0-9]+)?) percent over the year','i'))
 ) x(series_name,metric_name,kind,m)
 LOOP
 IF m IS NULL THEN CONTINUE;END IF;
 value_num:=m[2]::numeric*CASE WHEN lower(m[1])~'^(decreas|fall|fell)' THEN -1 ELSE 1 END;
 IF abs(value_num)>100 THEN RAISE EXCEPTION 'Invalid CPI';END IF;
 INSERT INTO fx_calendar_history.release_observation(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
 VALUES('BLS','USD',series_name,reference,'initial',release_at,clock_timestamp(),kind,metric_name,to_char(value_num,'FM990.0')||'%',uri,'official_storage_authorized') ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;added:=added+n;
 END LOOP;
 RETURN added;
END $$;
CREATE FUNCTION fx_calendar_history.collect_bls_cpi() RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,fx_calendar_history,fx_calendar_transport AS $$
DECLARE response fx_calendar_transport.http_response; page fx_calendar_transport.http_response; b text; m text[]; d date; stamp timestamptz; added integer:=0; n integer; fetched integer:=0; days date[]:='{}';
BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','5000');
 SELECT * INTO response FROM fx_calendar_transport.http_get('https://www.bls.gov/schedule/news_release/bls.ics');
 IF response.status<>200 OR response.content IS NULL OR octet_length(response.content)>2000000 OR response.content NOT LIKE 'BEGIN:VCALENDAR%' THEN RAISE EXCEPTION 'BLS official calendar unavailable';END IF;
 FOR b IN SELECT x FROM regexp_split_to_table(replace(response.content,chr(13),''),'BEGIN:VEVENT') x WHERE x ~ 'SUMMARY:Consumer Price Index([[:space:]]|$)' AND x !~ 'STATUS:(CANCELLED|TENTATIVE)' LOOP
  m:=regexp_match(b,'DTSTART;TZID=(?:US-Eastern|US/Eastern|America/New_York):([0-9]{4})([0-9]{2})([0-9]{2})T083000');
  IF m IS NULL THEN CONTINUE;END IF;
  d:=make_date(m[1]::int,m[2]::int,m[3]::int);stamp:=(d+time '08:30:00') AT TIME ZONE 'America/New_York';
  IF stamp<=clock_timestamp() AND d>=current_date-interval '400 days' AND NOT d=ANY(days) THEN days:=array_append(days,d);END IF;
 END LOOP;
 FOR d IN SELECT unnest(days) AS day ORDER BY day DESC LOOP
  stamp:=(d+time '08:30:00') AT TIME ZONE 'America/New_York';
  IF EXISTS(SELECT 1 FROM fx_calendar_history.release_observation WHERE provider='BLS' AND series_key='us-cpi-mom' AND value_kind='actual' AND released_at=stamp) THEN CONTINUE;END IF;
  EXIT WHEN fetched>=2;fetched:=fetched+1;
  SELECT * INTO page FROM fx_calendar_transport.http_get('https://www.bls.gov/news.release/archives/cpi_'||to_char(d,'MMDDYYYY')||'.htm');
  IF page.status<>200 OR page.content IS NULL OR octet_length(page.content)>2000000 THEN CONTINUE;END IF;
  BEGIN n:=fx_calendar_history.ingest_bls_cpi(page.content,d,stamp);added:=added+n;EXCEPTION WHEN OTHERS THEN RAISE WARNING 'BLS publication parse rejected on %',d;END;
 END LOOP;
 RETURN added;
END $$;
REVOKE ALL ON FUNCTION fx_calendar_history.ingest_bls_cpi(text,date,timestamptz),fx_calendar_history.collect_bls_cpi() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_history.ingest_bls_cpi(text,date,timestamptz),fx_calendar_history.collect_bls_cpi() TO fx_calendar_bls_writer;
COMMIT;
