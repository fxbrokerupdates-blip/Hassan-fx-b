-- Improve dispatch latency only. Keep existing per-source minimum 60-minute polling, robots restrictions, backoff, host leases and due gate.
do $job$ declare j bigint; begin
select jobid into j from cron.job where jobname='fx-news-safe-collector-candidate' and command='select fx_news_evidence.invoke_edge_collector()' and active;
if j is not null then perform cron.alter_job(j,schedule=>'*/5 * * * *'); end if;
end $job$;
