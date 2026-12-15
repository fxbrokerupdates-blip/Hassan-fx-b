begin;
alter table fx_news_evidence.edge_config add column probe_runner_enabled boolean not null default false,add column probe_runner_day date,add column probe_runner_daily_count integer not null default 0 check(probe_runner_daily_count between 0 and 2000),add column probe_runner_next_claim timestamptz;
create function public.news_probe_scheduled_claim() returns jsonb language plpgsql set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype; today date:=(now() at time zone 'UTC')::date; result jsonb; used int; n int;
begin
 if not pg_try_advisory_xact_lock(820005008) then return '[]';end if;
 select * into c from fx_news_evidence.edge_config where singleton and enabled and probe_runner_enabled and probe_host_hash is null for update;
 if not found then return '[]';end if;
 if c.probe_runner_next_claim>now() then return '[]';end if;
 used:=case when c.probe_runner_day=today then c.probe_runner_daily_count else 0 end;
 if used+(case when c.probe_host_day=today then c.probe_host_daily_count else 0 end)>1750 then return '[]';end if;
 result:=public.news_probe_runner_claim();n:=jsonb_array_length(result);
 update fx_news_evidence.edge_config set probe_runner_day=today,probe_runner_daily_count=used+n,probe_runner_next_claim=now()+interval '15 minutes' where singleton;
 return result;
end; $fn$;
revoke all on function public.news_probe_scheduled_claim() from public,anon,authenticated;
grant execute on function public.news_probe_scheduled_claim() to service_role;
update fx_news_evidence.edge_config set probe_runner_enabled=true where singleton;
commit;