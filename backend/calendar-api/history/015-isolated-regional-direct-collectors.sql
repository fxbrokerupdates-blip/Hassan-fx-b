-- Applied to isolated project uunqgrxixpbahftmdigc only, 2026-12-12. Never run on original production DB.
-- Requires migration 014 activated and existing official archive writer. Source-specific windows avoid unnecessary requests.
BEGIN;
CREATE OR REPLACE FUNCTION fx_calendar_archive.regional_cpi_append(p_provider text, p_currency text, p_series text, p_metric text, p_period text, p_prior text, p_stamp timestamp with time zone, p_value text, p_source text)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE n integer:=0; changed integer; prior_value text; prior_source text;
BEGIN
 IF p_stamp>now() OR p_value !~ '^[+-]?[0-9]+([.][0-9]+)?%$' OR abs(replace(p_value,'%','')::numeric)>100 THEN RAISE EXCEPTION 'Invalid regional release'; END IF;
 PERFORM pg_advisory_xact_lock(96122117);
 IF EXISTS(SELECT 1 FROM public.fx_calendar_official_archive WHERE provider=p_provider AND series_key=p_series AND reference_period=p_period AND release_stage='initial' AND value_kind='actual' AND (value_text<>p_value OR released_at<>p_stamp)) THEN RAISE EXCEPTION 'Conflicting regional release: % %',p_series,p_period; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fx_calendar_official_archive WHERE provider=p_provider AND series_key=p_series AND reference_period=p_period AND release_stage='initial' AND value_kind='actual') THEN
 INSERT INTO public.fx_calendar_official_archive(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url) VALUES(p_provider,p_currency,p_series,p_period,'initial',p_stamp,clock_timestamp(),'actual',p_metric,p_value,p_source) ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS changed=ROW_COUNT; n:=n+changed; END IF;
 SELECT min(value_text),min(source_url) INTO prior_value,prior_source FROM public.fx_calendar_official_archive WHERE provider=p_provider AND series_key=p_series AND reference_period=p_prior AND release_stage='initial' AND value_kind='actual' HAVING count(distinct value_text)=1 AND count(distinct source_url)=1;
 IF prior_value IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.fx_calendar_official_archive WHERE provider=p_provider AND series_key=p_series AND reference_period=p_period AND release_stage='initial' AND value_kind='previous') THEN
 INSERT INTO public.fx_calendar_official_archive(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url) VALUES(p_provider,p_currency,p_series,p_period,'initial',p_stamp,clock_timestamp(),'previous',p_metric,prior_value,prior_source) ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS changed=ROW_COUNT; n:=n+changed; END IF;
 RETURN n;
END $function$;

CREATE OR REPLACE FUNCTION fx_calendar_archive.collect_ch_cpi()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'fx_calendar_archive', 'fx_calendar_transport'
AS $function$
DECLARE r fx_calendar_transport.http_response; item jsonb; meta jsonb; url text; descr text; groupid text; m text[]; y text[]; stamp timestamptz; month_name text; yr text; d date; n integer:=0; matched integer:=0; mv text; av text; period text; prev text; payload jsonb;
BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','8000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 url:='https://www.newsd.admin.ch/v1/search?end_date='||to_char(current_date+1,'YYYY-MM-DD')||'T00%3A00%3A00Z&languages=en&limit=50&newsCategoryIDs=medienmitteilung&offset=0&publisherIDs=24&start_date='||to_char(current_date-75,'YYYY-MM-DD')||'T00%3A00%3A00Z';
 SELECT * INTO r FROM fx_calendar_transport.http_get(url);
 IF r.status<>200 OR r.content IS NULL OR length(r.content)>6000000 THEN RAISE EXCEPTION 'Swiss FSO API unavailable'; END IF;
 payload:=r.content::jsonb; IF jsonb_typeof(payload->'items') IS DISTINCT FROM 'array' OR jsonb_array_length(payload->'items')>50 THEN RAISE EXCEPTION 'Invalid Swiss FSO response'; END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(payload->'items') ORDER BY value->>'publishDate' LOOP
 meta:=item#>'{content,metadata}'; IF item->>'lang'<>'en' OR item->>'newsCategory'<>'medienmitteilung' OR coalesce(meta->>'title','') NOT LIKE 'Consumer prices%' THEN CONTINUE; END IF;
 descr:=meta->>'description'; groupid:=meta#>>'{language,groupId}';
 IF groupid IS NULL OR groupid !~ '^[A-Za-z0-9_-]+$' OR descr IS NULL OR descr NOT LIKE '%Federal Statistical Office (FSO).%' THEN CONTINUE; END IF;
 m:=regexp_match(descr,'^The Consumer Price Index [(]CPI[)] (fell|increased|rose) by ([0-9]+[.]?[0-9]*)% in ([A-Za-z]+) ([0-9]{4}) compared with the previous month');
 IF m IS NOT NULL THEN month_name:=m[3];yr:=m[4];mv:=CASE WHEN m[1]='fell' THEN '-' ELSE '' END||m[2]||'%';
 ELSE m:=regexp_match(descr,'^The Consumer Price Index [(]CPI[)] remained unchanged in ([A-Za-z]+) ([0-9]{4}) compared with the previous month');IF m IS NULL THEN CONTINUE; END IF;month_name:=m[1];yr:=m[2];mv:='0%'; END IF;
 y:=regexp_match(descr,'Inflation was ([+-]?[0-9]+[.]?[0-9]*)% compared with the same month of the previous year[.]');IF y IS NULL THEN CONTINUE; END IF;av:=regexp_replace(y[1],'^[+]','')||'%';
 IF month_name NOT IN ('January','February','March','April','May','June','July','August','September','October','November','December') THEN CONTINUE; END IF;
 d:=to_date('01 '||month_name||' '||yr,'DD Month YYYY');period:=to_char(d,'YYYY-MM');prev:=to_char(d-interval '1 month','YYYY-MM');
 IF item->>'publishDate' IS NULL OR item#>>'{content,systemdata,firstPublicationDate}' IS NULL THEN CONTINUE; END IF;
 stamp:=(item->>'publishDate')::timestamptz;
 IF stamp<>(item#>>'{content,systemdata,firstPublicationDate}')::timestamptz OR stamp>now() OR (stamp AT TIME ZONE 'Europe/Zurich')::date < (d+interval '1 month')::date OR (stamp AT TIME ZONE 'Europe/Zurich')::date >= (d+interval '2 months')::date THEN CONTINUE; END IF;
 url:='https://www.bfs.admin.ch/en/newnsb/'||groupid;
 n:=n+fx_calendar_archive.regional_cpi_append('Swiss Federal Statistical Office','CHF','ch-cpi-mom','Swiss CPI, month on month',period,prev,stamp,mv,url);
 n:=n+fx_calendar_archive.regional_cpi_append('Swiss Federal Statistical Office','CHF','ch-cpi-yoy','Swiss CPI, year on year',period,prev,stamp,av,url);matched:=matched+1;
 END LOOP;
 IF matched=0 THEN RAISE EXCEPTION 'No exact Swiss CPI release matched'; END IF;
 RETURN jsonb_build_object('matched_releases',matched,'inserted',n);
END $function$;

CREATE OR REPLACE FUNCTION fx_calendar_archive.collect_nz_cpi()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'fx_calendar_archive', 'fx_calendar_transport'
AS $function$
DECLARE r fx_calendar_transport.http_response; qdate date; qend date; prior date; month_name text; yr text; period text; prev text; url text; title text; descr text; pub text; m text[]; stamp timestamptz; n integer:=0; matched integer:=0; i integer; qv text; av text;
BEGIN
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','8000');
 PERFORM fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 FOR i IN REVERSE 2..1 LOOP
 qdate:=(date_trunc('quarter',now() AT TIME ZONE 'Pacific/Auckland')-make_interval(months=>i*3))::date; qend:=(qdate+interval '2 months')::date; prior:=(qdate-interval '3 months')::date;
 month_name:=trim(to_char(qend,'Month')); yr:=to_char(qend,'YYYY'); period:=to_char(qdate,'YYYY')||'-Q'||extract(quarter from qdate)::integer; prev:=to_char(prior,'YYYY')||'-Q'||extract(quarter from prior)::integer;
 url:='https://www.stats.govt.nz/information-releases/consumers-price-index-'||lower(month_name)||'-'||yr||'-quarter/';
 SELECT * INTO r FROM fx_calendar_transport.http_get(url);
 IF r.status=404 THEN CONTINUE; END IF;
 IF r.status<>200 OR r.content IS NULL OR length(r.content)>2000000 THEN RAISE EXCEPTION 'Stats NZ source unavailable'; END IF;
 title:=substring(r.content from '<title>([^<]+)</title>');
 descr:=substring(r.content from '<meta name="description" content="([^"]+)"');
 pub:=substring(r.content from 'PublicationDate&quot;:&quot;([^&]+)');
 IF title IS NULL OR title NOT LIKE 'Consumers price index: '||month_name||' '||yr||' quarter %' OR pub IS NULL OR pub !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2} 10:45:00$' THEN CONTINUE; END IF;
 stamp:=pub::timestamp AT TIME ZONE 'Pacific/Auckland';
 IF pub::timestamp::date<(qdate+interval '3 months')::date OR pub::timestamp::date>=(qdate+interval '5 months')::date OR stamp>now() THEN CONTINUE; END IF;
 m:=regexp_match(descr,'^The consumers price index [(]CPI[)] (increased|decreased|fell|rose) ([0-9]+[.]?[0-9]*) percent in the '||month_name||' '||yr||' quarter and ([0-9]+[.]?[0-9]*) percent in the 12 months to '||month_name||' '||yr||'[.]$');
 IF m IS NULL THEN CONTINUE; END IF;
 -- The second unsigned number in this template inherits the verb. Ambiguous mixed-sign descriptions fail closed.
 qv:=CASE WHEN m[1] IN ('decreased','fell') THEN '-' ELSE '' END||m[2]||'%'; av:=CASE WHEN m[1] IN ('decreased','fell') THEN '-' ELSE '' END||m[3]||'%';
 n:=n+fx_calendar_archive.regional_cpi_append('Stats NZ','NZD','nz-cpi-qoq','New Zealand CPI, quarter on quarter',period,prev,stamp,qv,url);
 n:=n+fx_calendar_archive.regional_cpi_append('Stats NZ','NZD','nz-cpi-yoy','New Zealand CPI, year on year',period,prev,stamp,av,url); matched:=matched+1;
 END LOOP;
 IF matched=0 THEN RAISE EXCEPTION 'No exact Stats NZ CPI release matched'; END IF;
 RETURN jsonb_build_object('matched_releases',matched,'inserted',n);
END $function$;
REVOKE ALL ON FUNCTION fx_calendar_archive.regional_cpi_append(text,text,text,text,text,text,timestamptz,text,text),fx_calendar_archive.collect_nz_cpi(),fx_calendar_archive.collect_ch_cpi() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION fx_calendar_archive.regional_cpi_append(text,text,text,text,text,text,timestamptz,text,text),fx_calendar_archive.collect_nz_cpi(),fx_calendar_archive.collect_ch_cpi() TO fx_calendar_archive_writer;
COMMIT;
SELECT cron.schedule('fx-calendar-nzd-cpi-direct-30m','18,48 * * * *',$job$BEGIN; SET LOCAL ROLE fx_calendar_archive_writer; SELECT CASE WHEN (extract(hour from now() AT TIME ZONE 'Pacific/Auckland')=11 AND extract(minute from now() AT TIME ZONE 'Pacific/Auckland')=18) OR (extract(month from now() AT TIME ZONE 'Pacific/Auckland') IN (1,4,7,10) AND extract(day from now() AT TIME ZONE 'Pacific/Auckland')>=15 AND extract(hour from now() AT TIME ZONE 'Pacific/Auckland') BETWEEN 10 AND 12) THEN fx_calendar_archive.collect_nz_cpi() ELSE jsonb_build_object('status','not_due') END; COMMIT;$job$) WHERE NOT EXISTS(SELECT 1 FROM cron.job WHERE jobname='fx-calendar-nzd-cpi-direct-30m');
SELECT cron.schedule('fx-calendar-chf-cpi-direct-30m','22,52 * * * *',$job$BEGIN; SET LOCAL ROLE fx_calendar_archive_writer; SELECT CASE WHEN (extract(hour from now() AT TIME ZONE 'Europe/Zurich')=9 AND extract(minute from now() AT TIME ZONE 'Europe/Zurich')=22) OR (extract(day from now() AT TIME ZONE 'Europe/Zurich')<=9 AND extract(hour from now() AT TIME ZONE 'Europe/Zurich') BETWEEN 8 AND 11) THEN fx_calendar_archive.collect_ch_cpi() ELSE jsonb_build_object('status','not_due') END; COMMIT;$job$) WHERE NOT EXISTS(SELECT 1 FROM cron.job WHERE jobname='fx-calendar-chf-cpi-direct-30m');
