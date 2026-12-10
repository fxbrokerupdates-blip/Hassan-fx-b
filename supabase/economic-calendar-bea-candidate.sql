-- Extension of accepted BLS architecture; production activation remains disabled.
BEGIN;
ALTER TABLE public.economic_calendar_collected ADD COLUMN IF NOT EXISTS provider text NOT NULL DEFAULT 'BLS';
ALTER TABLE public.economic_calendar_collected DROP CONSTRAINT IF EXISTS economic_calendar_collected_provider_check;
ALTER TABLE public.economic_calendar_collected ADD CONSTRAINT economic_calendar_collected_provider_check CHECK(provider IN ('BLS','BEA'));
ALTER TABLE public.economic_calendar_collected DROP CONSTRAINT IF EXISTS economic_calendar_collected_reference_check;
ALTER TABLE public.economic_calendar_collected ADD CONSTRAINT economic_calendar_collected_reference_check CHECK(reference ~ '^[0-9]{4}-((0[1-9]|1[0-2])|Q[1-4])$');
ALTER TABLE public.economic_calendar_collected DROP CONSTRAINT IF EXISTS economic_calendar_collected_name_reference_key;
CREATE UNIQUE INDEX IF NOT EXISTS economic_calendar_provider_reference_uq ON public.economic_calendar_collected(provider,name,reference);
ALTER TABLE public.economic_calendar_source_health DROP CONSTRAINT IF EXISTS economic_calendar_source_health_source_check;
ALTER TABLE public.economic_calendar_source_health ADD CONSTRAINT economic_calendar_source_health_source_check CHECK(source IN ('BLS','BEA'));
CREATE OR REPLACE FUNCTION public.import_official_calendar(p_provider text,p_events jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE e jsonb; old public.economic_calendar_collected%ROWTYPE; changed int:=0; expected_url text;
BEGIN
 IF NOT public.is_trusted_backend() THEN RAISE EXCEPTION 'Worker only' USING ERRCODE='42501'; END IF;
 IF p_provider NOT IN ('BLS','BEA') OR p_provider IS NULL THEN RAISE EXCEPTION 'Unsupported provider'; END IF;
 expected_url:=CASE p_provider WHEN 'BLS' THEN 'https://www.bls.gov/schedule/news_release/bls.ics' ELSE 'https://www.bea.gov/news/schedule/ics/online-calendar-subscription.ics' END;
 IF jsonb_typeof(p_events) IS DISTINCT FROM 'array' OR jsonb_array_length(p_events) NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'Invalid calendar batch'; END IF;
 IF (SELECT count(DISTINCT x->>'uid') FROM jsonb_array_elements(p_events) x)<>jsonb_array_length(p_events) THEN RAISE EXCEPTION 'Duplicate event UID'; END IF;
 PERFORM pg_advisory_xact_lock(77821399);
 FOR e IN SELECT value FROM jsonb_array_elements(p_events) LOOP
  IF e->>'provider' IS DISTINCT FROM p_provider OR e->>'currency' IS DISTINCT FROM 'USD' OR e->>'url' IS DISTINCT FROM expected_url OR (p_provider='BEA') IS DISTINCT FROM ((e->>'uid') LIKE 'bea:%') THEN RAISE EXCEPTION 'Invalid source'; END IF;
  SELECT * INTO old FROM public.economic_calendar_collected WHERE uid=e->>'uid';
  IF FOUND THEN
   IF old.provider<>p_provider THEN RAISE EXCEPTION 'Provider identity mismatch'; END IF;
   IF (e->>'sequence')::int<old.sequence THEN CONTINUE; END IF;
   IF old.reference IS DISTINCT FROM e->>'reference' OR old.name IS DISTINCT FROM e->>'name' THEN RAISE EXCEPTION 'Event identity changed'; END IF;
   IF (old.event_date,old.event_utc,old.sequence,old.cancelled,old.impact) IS NOT DISTINCT FROM ((e->>'date')::date,(e->>'utc')::timestamptz,(e->>'sequence')::int,(e->>'cancelled')::boolean,e->>'impact') THEN
    UPDATE public.economic_calendar_collected SET checked_at=now() WHERE uid=old.uid; CONTINUE;
   END IF;
  END IF;
  INSERT INTO public.economic_calendar_collected(provider,uid,reference,name,event_date,event_utc,sequence,cancelled,impact) VALUES(p_provider,e->>'uid',e->>'reference',e->>'name',(e->>'date')::date,(e->>'utc')::timestamptz,(e->>'sequence')::int,(e->>'cancelled')::boolean,e->>'impact')
  ON CONFLICT(uid) DO UPDATE SET event_date=excluded.event_date,event_utc=excluded.event_utc,sequence=excluded.sequence,cancelled=excluded.cancelled,impact=excluded.impact,checked_at=now();
  INSERT INTO public.economic_calendar_revisions(uid,snapshot) VALUES(e->>'uid',e); changed:=changed+1;
 END LOOP;
 INSERT INTO public.economic_calendar_source_health(source,last_success,last_attempt,last_status,record_count) VALUES(p_provider,now(),now(),'success',jsonb_array_length(p_events)) ON CONFLICT(source) DO UPDATE SET last_success=now(),last_attempt=now(),last_status='success',record_count=excluded.record_count;
 RETURN changed;
END $$;
REVOKE ALL ON FUNCTION public.import_official_calendar(text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.import_official_calendar(text,jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.import_bls_schedule(p_events jsonb) RETURNS integer LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT public.import_official_calendar('BLS',p_events) $$;
CREATE OR REPLACE FUNCTION public.record_official_calendar_failure(p_provider text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT public.is_trusted_backend() OR p_provider IS NULL OR p_provider NOT IN ('BLS','BEA') THEN RAISE EXCEPTION 'Worker only' USING ERRCODE='42501'; END IF;
 INSERT INTO public.economic_calendar_source_health(source,last_attempt,last_status) VALUES(p_provider,now(),'failed') ON CONFLICT(source) DO UPDATE SET last_attempt=now(),last_status='failed';
END $$;
REVOKE ALL ON FUNCTION public.record_official_calendar_failure(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_official_calendar_failure(text) TO service_role;
CREATE OR REPLACE FUNCTION public.record_bls_schedule_failure() RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT public.record_official_calendar_failure('BLS') $$;
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes) VALUES('economic_calendar_bea_refresh','BEA economic calendar refresh','Official BEA ICS; disabled pending transport acceptance and authorized activation',false,360) ON CONFLICT(key) DO NOTHING;
COMMIT;