begin;
-- Optional owner-controlled Python host. No credential exists until owner provisions it.
alter table fx_news_evidence.edge_config add column probe_host_hash text check(probe_host_hash is null or probe_host_hash~'^[a-f0-9]{64}$');
alter table fx_news_evidence.edge_config add column probe_host_next_claim timestamptz not null default '-infinity';
alter table fx_news_evidence.edge_config add column probe_host_day date;
alter table fx_news_evidence.edge_config add column probe_host_daily_count integer not null default 0 check(probe_host_daily_count between 0 and 2000);
grant select(probe_host_hash,probe_host_next_claim,probe_host_day,probe_host_daily_count),update(probe_host_next_claim,probe_host_day,probe_host_daily_count) on fx_news_evidence.edge_config to service_role;
create function public.news_probe_host_rpc(p_token text,p_op text,p_results jsonb default null) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype; batch jsonb; n integer; today date:=(now() at time zone 'UTC')::date;
begin
if p_token is null or p_token!~'^[a-f0-9]{64}$' then raise exception 'Unauthorized' using errcode='42501';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled and probe_host_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') for update;
if not found then raise exception 'Unauthorized' using errcode='42501';end if;
if p_op='claim' and p_results is null then
 if c.probe_host_next_claim>now() or (c.probe_host_day=today and c.probe_host_daily_count>1750) then return '[]';end if;
 batch:=public.news_probe_runner_claim();n:=jsonb_array_length(batch);
 update fx_news_evidence.edge_config set probe_host_next_claim=now()+interval '15 minutes',probe_host_day=today,probe_host_daily_count=(case when c.probe_host_day=today then c.probe_host_daily_count else 0 end)+n where singleton;
 return batch;
elsif p_op='finish' and jsonb_typeof(p_results)='array' and jsonb_array_length(p_results) between 1 and 20 then
 return public.news_probe_runner_finish(p_results);
end if;
raise exception 'Invalid operation';
end $fn$;
revoke all on function public.news_probe_host_rpc(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.news_probe_host_rpc(text,text,jsonb) to service_role;
commit;