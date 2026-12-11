-- Isolated candidate: publish only an invalidation signal, not raw provider data.
BEGIN;
CREATE TABLE IF NOT EXISTS public.economic_calendar_version (
 id smallint PRIMARY KEY CHECK(id=1),
 version bigint NOT NULL DEFAULT 0 CHECK(version>=0),
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.economic_calendar_version(id) VALUES(1) ON CONFLICT DO NOTHING;
ALTER TABLE public.economic_calendar_version ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.economic_calendar_version FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.economic_calendar_version TO anon,authenticated,service_role;
GRANT UPDATE(version,updated_at) ON public.economic_calendar_version TO service_role;
DROP POLICY IF EXISTS economic_calendar_version_read ON public.economic_calendar_version;
CREATE POLICY economic_calendar_version_read ON public.economic_calendar_version FOR SELECT TO anon,authenticated USING(true);
CREATE OR REPLACE FUNCTION public.bump_economic_calendar_version()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 UPDATE public.economic_calendar_version SET version=version+1,updated_at=clock_timestamp() WHERE id=1;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public.bump_economic_calendar_version() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bump_economic_calendar_version() TO service_role;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['economic_calendar_collected','economic_secondary_cache','bls_series_history','international_series_history'] LOOP
  EXECUTE format('DROP TRIGGER IF EXISTS calendar_version_changed ON public.%I',t);
  EXECUTE format('CREATE TRIGGER calendar_version_changed AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH STATEMENT EXECUTE FUNCTION public.bump_economic_calendar_version()',t);
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime' AND NOT puballtables)
 AND NOT EXISTS(SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='economic_calendar_version') THEN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.economic_calendar_version;
 END IF;
END $$;
COMMIT;
