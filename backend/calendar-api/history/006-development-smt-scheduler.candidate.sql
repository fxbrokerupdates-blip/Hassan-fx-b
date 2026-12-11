-- Development only. Requires migration 005 and pg_cron. Never expose raw feed.
SELECT cron.schedule('fx-calendar-smt-dev-15m','*/15 * * * *','SET LOCAL ROLE fx_calendar_forecast_writer; SELECT fx_calendar_history.collect_smt_forecast();') WHERE NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname='fx-calendar-smt-dev-15m');
