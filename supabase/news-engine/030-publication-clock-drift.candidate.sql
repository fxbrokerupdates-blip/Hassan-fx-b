-- Poll the existing due-time lock every minute, preserving its configured interval, enabled flag and duplicate-job protection. Avoid five-minute cron phase drift.
select cron.alter_job(jobid,schedule:='* * * * *') from cron.job where jobname='fx-scheduled-content-publish' and schedule='2-57/5 * * * *';
-- Rollback: select cron.alter_job(jobid,schedule:='2-57/5 * * * *') from cron.job where jobname='fx-scheduled-content-publish';
