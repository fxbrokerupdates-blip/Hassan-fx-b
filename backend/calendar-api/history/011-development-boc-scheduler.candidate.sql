-- Development only. Preserve 30-minute cadence and restricted role.
SELECT cron.schedule('fx-calendar-boc-dev-30m','15,45 * * * *','SET LOCAL ROLE fx_calendar_boc_writer; SELECT fx_calendar_history.collect_boc_policy(); SELECT fx_calendar_history.publish_boc_history();');
