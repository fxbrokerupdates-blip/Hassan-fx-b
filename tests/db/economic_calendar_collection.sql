-- Disposable transaction; actual database permissions, revision and failure semantics.
BEGIN;
SET LOCAL ROLE service_role;
SELECT public.import_bls_schedule('[{"uid":"fixture-cpi","reference":"2026-11","name":"CPI — November","date":"2026-12-10","utc":"2026-12-10T13:30:00Z","sequence":0,"cancelled":false,"impact":"High","currency":"USD","provider":"BLS","url":"https://www.bls.gov/schedule/news_release/bls.ics"}]');
SELECT public.import_bls_schedule('[{"uid":"fixture-cpi","reference":"2026-11","name":"CPI — November","date":"2026-12-10","utc":"2026-12-10T13:30:00Z","sequence":0,"cancelled":false,"impact":"High","currency":"USD","provider":"BLS","url":"https://www.bls.gov/schedule/news_release/bls.ics"}]');
SELECT public.import_bls_schedule('[{"uid":"fixture-cpi","reference":"2026-11","name":"CPI — November","date":"2026-12-11","utc":"2026-12-11T13:30:00Z","sequence":1,"cancelled":true,"impact":"High","currency":"USD","provider":"BLS","url":"https://www.bls.gov/schedule/news_release/bls.ics"}]');
SELECT public.record_bls_schedule_failure();
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.economic_calendar_revisions WHERE uid='fixture-cpi')<>2 THEN RAISE EXCEPTION 'Revision replay failure'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.economic_calendar_collected WHERE uid='fixture-cpi' AND cancelled AND event_date='2026-12-11') THEN RAISE EXCEPTION 'Cancellation missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.economic_calendar_source_health WHERE source='BLS' AND last_success IS NOT NULL AND last_status='failed') THEN RAISE EXCEPTION 'Failure destroyed success'; END IF;
 IF has_function_privilege('anon','public.import_bls_schedule(jsonb)','execute') OR has_function_privilege('authenticated','public.import_bls_schedule(jsonb)','execute') OR has_table_privilege('authenticated','public.economic_calendar_collected','update') THEN RAISE EXCEPTION 'Unauthorized calendar mutation'; END IF;
END $$;
ROLLBACK;