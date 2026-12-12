begin;
grant update (probe_runner_day,probe_runner_daily_count,probe_runner_next_claim) on fx_news_evidence.edge_config to service_role;
commit;