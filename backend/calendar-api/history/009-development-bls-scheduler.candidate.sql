-- Development only; existing scheduler collects original releases and publishes only official BLS values.
SELECT cron.schedule('fx-calendar-bls-dev-30m','7,37 * * * *','SET LOCAL ROLE fx_calendar_bls_writer; SELECT fx_calendar_history.collect_bls_cpi(); SELECT fx_calendar_history.publish_bls_history();');
