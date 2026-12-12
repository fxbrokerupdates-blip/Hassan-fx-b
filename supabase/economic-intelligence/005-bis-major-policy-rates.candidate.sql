begin;
insert into fx_macro.indicators(key,label,category,target) values('policy_rate_monthly','Central bank policy rate — monthly end of period','monetary_credit',false);
update fx_macro.providers set rights_url='https://data.bis.org/help/legal',attribution='Bank for International Settlements (BIS), central bank policy rates; no additional charge for access' where provider='BIS';
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('BIS','policy_rate','WS_CBPOL/D','daily','percent','BIS central bank policy rates — daily end of period','https://data.bis.org/help/legal','BIS and reporting central banks',now(),true),
('BIS','policy_rate_monthly','WS_CBPOL/M','monthly','percent','BIS central bank policy rates — monthly end of period','https://data.bis.org/help/legal','BIS and reporting central banks',now(),true);
alter table public.macro_observations add column observation_status text check(observation_status is null or observation_status~'^[A-Z]$');
create table fx_macro.bis_jobs(mode text primary key check(mode in ('backfill','daily','monthly')),next_due timestamptz not null default now(),last_success timestamptz,state text not null default 'pending' check(state in ('pending','success','retry')),attempts integer not null default 0,stored_rows int,last_status text);
insert into fx_macro.bis_jobs(mode) values('backfill'),('daily'),('monthly');
alter table fx_macro.bis_jobs enable row level security;
revoke all on fx_macro.bis_jobs from public,anon,authenticated,service_role;
create function fx_macro.import_bis(p_mode text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare h record;f text;ind text;freq text;code text;url text;n int;changed int;countries int;lo date;hi date;body_bytes int;failure text;max_bytes int;min_rows int;
begin
if not pg_try_advisory_xact_lock(719000994) then return '{"status":"busy"}';end if;
if p_mode not in ('backfill','daily','monthly') then raise exception 'Invalid collection mode';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
f:=case when p_mode='monthly' then 'M' else 'D' end;
ind:=case when f='M' then 'policy_rate_monthly' else 'policy_rate' end;
freq:=case when f='M' then 'monthly' else 'daily' end;code:='WS_CBPOL/'||f;
max_bytes:=case when p_mode='backfill' then 60000000 else 5000000 end;
min_rows:=case when p_mode='backfill' then 40000 else 2500 end;
url:='https://stats.bis.org/api/v1/data/WS_CBPOL/'||f||'.US+XM+GB+JP+AU+NZ+CA+CH+CN?'||(case p_mode when 'backfill' then 'startPeriod=2000-01-01' when 'monthly' then 'startPeriod=2000-01' else 'lastNObservations=400' end)||'&format=csv';
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','30000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_get(url);perform fx_calendar_transport.http_reset_curlopt();
body_bytes:=octet_length(h.content);
if h.status<>200 or body_bytes>max_bytes then raise exception 'BIS transport %',h.status;end if;
if trim(trailing E'\r' from split_part(h.content,E'\n',1))<>'FREQ,REF_AREA,UNIT_MEASURE,UNIT_MULT,TIME_FORMAT,COMPILATION,DECIMALS,SOURCE_REF,SUPP_INFO_BREAKS,TITLE,TIME_PERIOD,OBS_VALUE,OBS_STATUS,OBS_CONF,OBS_PRE_BREAK' then raise exception 'BIS header identity';end if;
with incoming as materialized (
select split_part(line,',',2) area,(case when f='M' then m[1]||'-01' else m[1] end)::date period,m[2]::numeric value,m[3] obs_status
from regexp_split_to_table(h.content,E'\r?\n') line
cross join lateral regexp_match(line,case when f='M' then ',([0-9]{4}-[0-9]{2}),(-?[0-9]+(?:\.[0-9]+)?),([A-Z]),F,[^,]*$' else ',([0-9]{4}-[0-9]{2}-[0-9]{2}),(-?[0-9]+(?:\.[0-9]+)?),([A-Z]),F,[^,]*$' end) m
where split_part(line,',',1)=f and split_part(line,',',2) in ('US','XM','GB','JP','AU','NZ','CA','CH','CN') and split_part(line,',',3)='368' and split_part(line,',',4)='0'
and (case when f='M' then m[1]||'-01' else m[1] end)::date between date '2000-01-01' and current_date and m[2]::numeric between -10 and 100
), audit as (
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
select 'BIS',i.area,ind,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o on o.provider='BIS' and o.area=i.area and o.indicator=ind and o.period=i.period where o.value is distinct from i.value returning 1
), upserted as (
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,observation_status)
select 'BIS',i.area,ind,i.period,i.value,freq,'percent',code,i.obs_status from incoming i
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,observation_status=excluded.observation_status,fetched_at=now()
where (macro_observations.value,macro_observations.frequency,macro_observations.unit,macro_observations.source_series,macro_observations.observation_status) is distinct from (excluded.value,excluded.frequency,excluded.unit,excluded.source_series,excluded.observation_status) returning 1
) select count(*),count(distinct area),min(period),max(period),(select count(*) from upserted) into n,countries,lo,hi,changed from incoming;
if countries<>9 or n<min_rows or (p_mode<>'daily' and lo>date '2001-01-01') or hi<current_date-interval '90 days' then raise exception 'BIS incomplete response: % rows / % economies',n,countries;end if;
update fx_macro.bis_jobs set state='success',last_success=now(),attempts=0,stored_rows=n,last_status='success',next_due=case p_mode when 'backfill' then 'infinity'::timestamptz when 'monthly' then now()+interval '30 days' else now()+interval '1 day' end where mode=p_mode;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(code,extract(year from lo),extract(year from hi),'success',n,n,changed,body_bytes);
return jsonb_build_object('status','success','mode',p_mode,'observations',n,'economies',countries,'earliest',lo,'latest',hi,'changed',changed,'bytes',body_bytes);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.bis_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where mode=p_mode;
insert into fx_macro.runs(series_code,status,bytes) values(code,'retry',body_bytes);
return jsonb_build_object('status','retry','mode',p_mode,'reason',failure);
end;
end;
$fn$;
create function fx_macro.run_bis_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare m text;
begin
select mode into m from fx_macro.bis_jobs where next_due<=now() and mode<>'backfill' order by next_due,mode limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_bis(m);
end $fn$;
revoke all on function fx_macro.import_bis(text),fx_macro.run_bis_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-bis-isolated','7 * * * *','select fx_macro.run_bis_due();');
commit;