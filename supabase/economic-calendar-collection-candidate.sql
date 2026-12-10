BEGIN;
CREATE TABLE IF NOT EXISTS public.economic_calendar_collected(
 uid text PRIMARY KEY CHECK(length(uid) between 1 and 300), reference text NOT NULL CHECK(reference ~ '^[0-9]{4}-[0-9]{2}$'),
 name text NOT NULL, event_date date NOT NULL, event_utc timestamptz, sequence integer NOT NULL CHECK(sequence>=0),
 cancelled boolean NOT NULL, impact text NOT NULL CHECK(impact IN ('High','Medium')), checked_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(name,reference)
);
CREATE TABLE IF NOT EXISTS public.economic_calendar_revisions(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, uid text NOT NULL REFERENCES public.economic_calendar_collected(uid),
 recorded_at timestamptz NOT NULL DEFAULT now(), snapshot jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS public.economic_calendar_source_health(
 source text PRIMARY KEY CHECK(source='BLS'), last_success timestamptz,last_attempt timestamptz,last_status text CHECK(last_status IN ('success','failed')),record_count integer NOT NULL DEFAULT 0
);
ALTER TABLE public.economic_calendar_collected ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.economic_calendar_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.economic_calendar_source_health ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.economic_calendar_collected,public.economic_calendar_revisions,public.economic_calendar_source_health FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE public.economic_calendar_revisions_id_seq FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.economic_calendar_collected,public.economic_calendar_source_health TO anon,authenticated,service_role;
DROP POLICY IF EXISTS calendar_public_read ON public.economic_calendar_collected;
CREATE POLICY calendar_public_read ON public.economic_calendar_collected FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS calendar_health_read ON public.economic_calendar_source_health;
CREATE POLICY calendar_health_read ON public.economic_calendar_source_health FOR SELECT TO anon,authenticated USING(true);
CREATE OR REPLACE FUNCTION public.import_bls_schedule(p_events jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE e jsonb; old public.economic_calendar_collected%ROWTYPE; changed int:=0;
BEGIN
 IF NOT public.is_trusted_backend() THEN RAISE EXCEPTION 'Worker only' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_events) IS DISTINCT FROM 'array' OR jsonb_array_length(p_events) NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'Invalid calendar batch'; END IF;
 IF (SELECT count(DISTINCT x->>'uid') FROM jsonb_array_elements(p_events) x)<>jsonb_array_length(p_events) THEN RAISE EXCEPTION 'Duplicate event UID'; END IF;
 PERFORM pg_advisory_xact_lock(77821399);
 FOR e IN SELECT value FROM jsonb_array_elements(p_events) LOOP
  IF e->>'provider' IS DISTINCT FROM 'BLS' OR e->>'currency' IS DISTINCT FROM 'USD' OR e->>'url' IS DISTINCT FROM 'https://www.bls.gov/schedule/news_release/bls.ics' THEN RAISE EXCEPTION 'Invalid source'; END IF;
  SELECT * INTO old FROM public.economic_calendar_collected WHERE uid=e->>'uid';
  IF FOUND THEN
   IF (e->>'sequence')::int<old.sequence THEN CONTINUE; END IF;
   IF old.reference IS DISTINCT FROM e->>'reference' OR old.name IS DISTINCT FROM e->>'name' THEN RAISE EXCEPTION 'Event identity changed'; END IF;
   IF (old.event_date,old.event_utc,old.sequence,old.cancelled,old.impact) IS NOT DISTINCT FROM ((e->>'date')::date,(e->>'utc')::timestamptz,(e->>'sequence')::int,(e->>'cancelled')::boolean,e->>'impact') THEN
    UPDATE public.economic_calendar_collected SET checked_at=now() WHERE uid=old.uid; CONTINUE;
   END IF;
  END IF;
  INSERT INTO public.economic_calendar_collected(uid,reference,name,event_date,event_utc,sequence,cancelled,impact) VALUES(e->>'uid',e->>'reference',e->>'name',(e->>'date')::date,(e->>'utc')::timestamptz,(e->>'sequence')::int,(e->>'cancelled')::boolean,e->>'impact')
  ON CONFLICT(uid) DO UPDATE SET event_date=excluded.event_date,event_utc=excluded.event_utc,sequence=excluded.sequence,cancelled=excluded.cancelled,impact=excluded.impact,checked_at=now();
  INSERT INTO public.economic_calendar_revisions(uid,snapshot) VALUES(e->>'uid',e); changed:=changed+1;
 END LOOP;
 INSERT INTO public.economic_calendar_source_health(source,last_success,last_attempt,last_status,record_count) VALUES('BLS',now(),now(),'success',jsonb_array_length(p_events)) ON CONFLICT(source) DO UPDATE SET last_success=now(),last_attempt=now(),last_status='success',record_count=excluded.record_count;
 RETURN changed;
END $$;
REVOKE ALL ON FUNCTION public.import_bls_schedule(jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.import_bls_schedule(jsonb) TO service_role;
CREATE OR REPLACE FUNCTION public.record_bls_schedule_failure()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT public.is_trusted_backend() THEN RAISE EXCEPTION 'Worker only' USING ERRCODE='42501'; END IF;
 INSERT INTO public.economic_calendar_source_health(source,last_attempt,last_status) VALUES('BLS',now(),'failed') ON CONFLICT(source) DO UPDATE SET last_attempt=now(),last_status='failed';
END $$;
REVOKE ALL ON FUNCTION public.record_bls_schedule_failure() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_bls_schedule_failure() TO service_role;
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes) VALUES('economic_calendar_refresh','Official economic calendar refresh','BLS official calendar subscription; live activation after source acceptance',false,360) ON CONFLICT(key) DO NOTHING;
COMMIT;