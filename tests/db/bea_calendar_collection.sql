BEGIN;
SET LOCAL ROLE service_role;
SELECT public.import_official_calendar('BEA','[{"uid":"bea:fixture-q3","reference":"2026-Q3","name":"GDP — Q3 third estimate","date":"2026-12-23","utc":"2026-12-23T13:30:00Z","sequence":0,"cancelled":false,"impact":"High","currency":"USD","provider":"BEA","url":"https://www.bea.gov/news/schedule/ics/online-calendar-subscription.ics"}]');
SELECT public.import_official_calendar('BEA','[{"uid":"bea:fixture-q3","reference":"2026-Q3","name":"GDP — Q3 third estimate","date":"2026-12-23","utc":"2026-12-23T13:30:00Z","sequence":0,"cancelled":false,"impact":"High","currency":"USD","provider":"BEA","url":"https://www.bea.gov/news/schedule/ics/online-calendar-subscription.ics"}]');
SELECT public.import_official_calendar('BEA','[{"uid":"bea:fixture-q3","reference":"2026-Q3","name":"GDP — Q3 third estimate","date":"2026-12-24","utc":"2026-12-24T13:30:00Z","sequence":1,"cancelled":true,"impact":"High","currency":"USD","provider":"BEA","url":"https://www.bea.gov/news/schedule/ics/online-calendar-subscription.ics"}]');
SELECT public.record_bls_schedule_failure();
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.economic_calendar_revisions WHERE uid='bea:fixture-q3')<>2 THEN RAISE EXCEPTION 'Revision mismatch'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.economic_calendar_collected WHERE provider='BEA' AND uid='bea:fixture-q3' AND cancelled AND event_date='2026-12-24') THEN RAISE EXCEPTION 'Missing changed event'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.economic_calendar_source_health WHERE source='BEA' AND last_status='success') THEN RAISE EXCEPTION 'BLS failure affected BEA'; END IF;
 IF has_function_privilege('authenticated','public.import_official_calendar(text,jsonb)','execute') OR has_function_privilege('anon','public.import_official_calendar(text,jsonb)','execute') THEN RAISE EXCEPTION 'Unauthorized import'; END IF;
END $$;
ROLLBACK;