-- Isolated runtime acceptance only. Simulated HTTP transport, rollback all changes.
BEGIN;
DO $guard$ BEGIN
 IF to_regnamespace('net') IS NOT NULL OR to_regnamespace('fx_news_private') IS NOT NULL THEN RAISE EXCEPTION 'Runtime acceptance requires isolated database without real transport';END IF;
END $guard$;
CREATE SCHEMA net;
CREATE SCHEMA fx_news_private;
CREATE TABLE net.test_requests(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,url text NOT NULL);
CREATE TABLE net._http_response(id bigint PRIMARY KEY,status_code integer,timed_out boolean DEFAULT false,error_msg text,content text);
CREATE FUNCTION net.http_get(url text,headers jsonb,timeout_milliseconds integer) RETURNS bigint LANGUAGE sql SET search_path TO pg_catalog AS $$ INSERT INTO net.test_requests(url) VALUES($1) RETURNING id $$;
CREATE TABLE fx_news_private.feed_requests(request_id bigint PRIMARY KEY,source_id uuid NOT NULL,run_id uuid NOT NULL,requested_at timestamptz NOT NULL DEFAULT now());
\ir ../../supabase/official-news-worker.sql
DO $runtime$
DECLARE blocked uuid; transient uuid; healthy uuid; i integer; result jsonb; rss text; req record; http_code integer;
BEGIN
 UPDATE public.news_sources SET enabled=false;
 INSERT INTO public.scheduled_jobs(key,name,enabled) VALUES('news_refresh','Isolated test',true) ON CONFLICT(key) DO UPDATE SET enabled=true;
 INSERT INTO public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,auto_publish,next_run_at)
 VALUES('Runtime access-denial fixture','https://www.bankofcanada.ca/content_type/press-releases/feed/','central_bank','trading',true,true,false,now()) RETURNING id INTO blocked;
 INSERT INTO public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,auto_publish,next_run_at)
 VALUES('Runtime transient fixture','https://www.ecb.europa.eu/rss/press.html','central_bank','trading',true,true,false,now()) RETURNING id INTO transient;
 INSERT INTO public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,auto_publish,next_run_at)
 VALUES('Runtime healthy fixture','https://www.federalreserve.gov/feeds/press_monetary.xml','central_bank','trading',true,true,false,now()) RETURNING id INTO healthy;
 FOR i IN 1..3 LOOP
  result:=fx_news_private.refresh();
  IF (result->>'queued')::integer<>3 THEN RAISE EXCEPTION 'Expected three queued: % %',i,result;END IF;
  FOR req IN SELECT * FROM fx_news_private.feed_requests LOOP
   http_code:=CASE WHEN req.source_id=blocked THEN 403 WHEN req.source_id=transient AND i=1 THEN 429 WHEN req.source_id=transient AND i=2 THEN 500 ELSE 200 END;
   rss:='<rss><channel><item><title>Isolated runtime release '||i||'</title><link>'||CASE WHEN req.source_id=healthy THEN 'https://www.federalreserve.gov/' WHEN req.source_id=transient THEN 'https://www.ecb.europa.eu/' ELSE 'https://www.bankofcanada.ca/' END||'fixture/runtime-'||i||'</link><pubDate>'||to_char((now()-interval '1 hour') AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"')||'</pubDate></item></channel></rss>';
   INSERT INTO net._http_response(id,status_code,content) VALUES(req.request_id,http_code,rss);
  END LOOP;
  result:=fx_news_private.refresh();
  IF (result->>'failed')::integer<>(CASE WHEN i<3 THEN 2 ELSE 1 END) OR (result->>'finished')::integer<>(CASE WHEN i<3 THEN 1 ELSE 2 END) THEN RAISE EXCEPTION 'Mixed source results incorrect: % %',i,result;END IF;
  IF NOT EXISTS(SELECT 1 FROM public.news_sources WHERE id=blocked AND consecutive_failures=i AND enabled=(i<3) AND last_error='HTTP fetch failed: 403' AND locked_until IS NULL) THEN RAISE EXCEPTION '403 counter/pause incorrect %',i;END IF;
  IF NOT EXISTS(SELECT 1 FROM public.news_sources WHERE id=transient AND enabled AND consecutive_failures=(CASE WHEN i<3 THEN i ELSE 0 END) AND locked_until IS NULL AND (i<3 OR last_error IS NULL AND last_success_at IS NOT NULL)) THEN RAISE EXCEPTION 'Transient recovery incorrect %',i;END IF;
  IF NOT EXISTS(SELECT 1 FROM public.news_sources WHERE id=healthy AND enabled AND consecutive_failures=0 AND last_success_at IS NOT NULL AND last_error IS NULL AND articles_collected=i) THEN RAISE EXCEPTION 'Healthy source interrupted %',i;END IF;
  IF (SELECT count(*) FROM fx_news_private.feed_requests)<>0 THEN RAISE EXCEPTION 'Completed requests not cleared';END IF;
  UPDATE public.news_sources SET next_run_at=now()-interval '1 second' WHERE id IN(blocked,transient,healthy);
 END LOOP;
 IF (SELECT count(*) FROM public.news_source_errors WHERE source_id=blocked AND http_status=403)<>3 OR (SELECT count(*) FROM public.news_source_errors WHERE source_id=transient AND http_status IN(429,500))<>2 OR (SELECT count(*) FROM public.news_source_runs WHERE source_id=healthy AND status='success')<>3 THEN RAISE EXCEPTION 'Persistent monitoring mismatch';END IF;
 result:=fx_news_private.refresh();
 IF (result->>'queued')::integer<>2 OR EXISTS(SELECT 1 FROM fx_news_private.feed_requests WHERE source_id=blocked) THEN RAISE EXCEPTION 'Paused source still scheduled';END IF;
 UPDATE public.news_sources SET enabled=true,next_run_at=now() WHERE id=blocked;
 result:=fx_news_private.refresh();
 IF (result->>'queued')::integer<>1 THEN RAISE EXCEPTION 'Authorized re-enable not scheduled';END IF;
 FOR req IN SELECT * FROM fx_news_private.feed_requests LOOP
  INSERT INTO net._http_response(id,status_code,content) VALUES(req.request_id,200,'<rss><channel><title>Valid empty feed</title></channel></rss>');
 END LOOP;
 result:=fx_news_private.refresh();
 IF (result->>'finished')::integer<>3 OR (result->>'failed')::integer<>0 THEN RAISE EXCEPTION 'Recovery results incorrect';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.news_sources WHERE id=blocked AND enabled AND consecutive_failures=0 AND last_error IS NULL AND last_success_at IS NOT NULL AND error_count=3) THEN RAISE EXCEPTION 'Recovery reset/history incorrect';END IF;
 IF (SELECT count(*) FROM public.news_articles WHERE source_id IN(blocked,transient,healthy) AND status='pending_review' AND published_at IS NULL)<>4 THEN RAISE EXCEPTION 'Editorial boundary incorrect';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.scheduled_jobs WHERE key='news_refresh' AND last_status='success' AND last_error IS NULL) THEN RAISE EXCEPTION 'Scheduler monitoring did not recover';END IF;
END $runtime$;
ROLLBACK;
\echo PASS: actual worker runtime with simulated HTTP transport, pause, isolation, retry, recovery and persistent monitoring
