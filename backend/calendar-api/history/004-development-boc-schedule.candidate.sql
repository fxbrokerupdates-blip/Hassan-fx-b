-- Staging-only scheduler: postgres identity matches existing BEA staging collector.
-- Do not apply in production without reviewed least-privilege identity and verified recovery.
select cron.schedule('fx-calendar-boc-dev-30m','15,45 * * * *','select fx_calendar_history.collect_boc_policy()') as jobid
where not exists (select 1 from cron.job where jobname='fx-calendar-boc-dev-30m')
and exists (select 1 from fx_calendar_history.release_observation where provider='Bank of Canada' and value_kind='actual');
