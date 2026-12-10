-- Development-only job: fixed public API, no credential, no third-party consensus.
-- Verify private schema and non-login writer role first.
CREATE EXTENSION IF NOT EXISTS pg_cron;
SELECT cron.schedule('fx-calendar-bea-dev-30m','*/30 * * * *',
$job$BEGIN; SET LOCAL ROLE fx_calendar_bea_writer; SELECT fx_calendar_history.collect_bea_gdp(); COMMIT;$job$);
-- Verify active job; inspect cron.job_run_details after scheduled execution.
-- Disable only this job with SELECT cron.unschedule('fx-calendar-bea-dev-30m');
-- Do not apply to production until backup, restore, quotas, security and live scheduled acceptance are verified.
