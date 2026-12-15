begin;
create table fx_macro.bis_backfill_windows(year_start int primary key,year_end int not null check(year_end=year_start+1),state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null default now(),attempts int not null default 0,last_success timestamptz,last_status text,stored_rows int);
insert into fx_macro.bis_backfill_windows(year_start,year_end) select y,y+1 from generate_series(2000,2024,2)y;
alter table fx_macro.bis_backfill_windows enable row level security;
revoke all on fx_macro.bis_backfill_windows from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION fx_macro.import_bis_window(p_start integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare h record;f text;ind text;freq text;code text;url text;n int;changed int;countries int;lo date;hi date;body_bytes int;failure text;max_bytes int;min_rows int;w fx_macro.bis_backfill_windows%rowtype;
begin
if not pg_try_advisory_xact_lock(719000994) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
select * into w from fx_macro.bis_backfill_windows where year_start=p_start;
if not found or w.next_due>now() then return '{"status":"not_due"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
f:='D';ind:='policy_rate';freq:='daily';code:='WS_CBPOL/D';max_bytes:=5000000;min_rows:=4000;
url:='https://stats.bis.org/api/v1/data/WS_CBPOL/D.US+XM+GB+JP+AU+NZ+CA+CH+CN?startPeriod='||w.year_start||'-01-01&endPeriod='||w.year_end||'-12-31&format=csv';
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','30000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_get(url);perform fx_calendar_transport.http_reset_curlopt();
body_bytes:=octet_length(h.content);
if h.status<>200 or body_bytes>max_bytes then raise exception 'BIS transport %',h.status;end if;
if trim(trailing E'\r' from split_part(h.content,E'\n',1))<>'FREQ,REF_AREA,UNIT_MEASURE,UNIT_MULT,TIME_FORMAT,COMPILATION,DECIMALS,SOURCE_REF,SUPP_INFO_BREAKS,TITLE,TIME_PERIOD,OBS_VALUE,OBS_STATUS,OBS_CONF,OBS_PRE_BREAK' then raise exception 'BIS header identity';end if;
with incoming as materialized (
select split_part(line,',',2) area,(case when f='M' then m[1]||'-01' else m[1] end)::date period,m[2]::numeric value,m[3] obs_status
from string_to_table(h.content,E'\n') raw_line
cross join lateral (select rtrim(raw_line,E'\r') line) parsed
cross join lateral regexp_match(line,case when f='M' then ',([0-9]{4}-[0-9]{2}),(-?[0-9]+(?:\.[0-9]+)?),([A-Z]),F,[^,]*$' else ',([0-9]{4}-[0-9]{2}-[0-9]{2}),(-?[0-9]+(?:\.[0-9]+)?),([A-Z]),F,[^,]*$' end) m
where split_part(line,',',1)=f and split_part(line,',',2) in ('US','XM','GB','JP','AU','NZ','CA','CH','CN') and split_part(line,',',3)='368' and split_part(line,',',4)='0'
and (case when f='M' then m[1]||'-01' else m[1] end)::date between make_date(w.year_start,1,1) and make_date(w.year_end,12,31) and m[2]::numeric between -10 and 100
), audit as (
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
select 'BIS',i.area,ind,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o on o.provider='BIS' and o.area=i.area and o.indicator=ind and o.period=i.period where o.value is distinct from i.value returning 1
), upserted as (
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,observation_status)
select 'BIS',i.area,ind,i.period,i.value,freq,'percent',code,i.obs_status from incoming i
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,observation_status=excluded.observation_status,fetched_at=now()
where (macro_observations.value,macro_observations.frequency,macro_observations.unit,macro_observations.source_series,macro_observations.observation_status) is distinct from (excluded.value,excluded.frequency,excluded.unit,excluded.source_series,excluded.observation_status) returning 1
) select count(*),count(distinct area),min(period),max(period),(select count(*) from upserted) into n,countries,lo,hi,changed from incoming;
if countries<>9 or n<min_rows or lo>make_date(w.year_start,1,1)+31 or hi<make_date(w.year_end,12,31)-31 then raise exception 'BIS incomplete response: % rows / % economies',n,countries;end if;
update fx_macro.bis_backfill_windows set state='success',last_success=now(),attempts=0,stored_rows=n,last_status='success',next_due='infinity' where year_start=p_start;
update fx_macro.bis_jobs set state=case when not exists(select 1 from fx_macro.bis_backfill_windows where state<>'success') then 'success' else 'pending' end,stored_rows=(select count(*) from public.macro_observations where provider='BIS' and indicator='policy_rate'),last_status='Partitioned daily archive; '||(select count(*) from fx_macro.bis_backfill_windows where state='success')||' windows complete',last_success=now() where mode='backfill';
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(code,extract(year from lo),extract(year from hi),'success',n,n,changed,body_bytes);
return jsonb_build_object('status','success','window',p_start,'observations',n,'economies',countries,'earliest',lo,'latest',hi,'changed',changed,'bytes',body_bytes);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.bis_backfill_windows set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where year_start=p_start;
insert into fx_macro.runs(series_code,status,bytes) values(code,'retry',body_bytes);
return jsonb_build_object('status','retry','window',p_start,'reason',failure);
end;
end;
$function$;
create function fx_macro.run_bis_backfill_due() returns jsonb language plpgsql set search_path=pg_catalog as $fn$
declare y int;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
select year_start into y from fx_macro.bis_backfill_windows where next_due<=now() and state<>'success' order by next_due,year_start limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_bis_window(y);end $fn$;
revoke all on function fx_macro.import_bis_window(int),fx_macro.run_bis_backfill_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-bis-backfill-isolated','4,19,34,49 * * * *','select fx_macro.run_bis_backfill_due();');
CREATE OR REPLACE FUNCTION fx_macro.admin_health()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
if auth.uid() is null or not(coalesce(public.has_permission('health.view'),false) or coalesce(public.has_permission('jobs.manage'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
return jsonb_build_object(
'observations',(select count(*) from public.macro_observations),
'economies',(select count(distinct o.area) from public.macro_observations o join fx_macro.economies e using(area) where e.kind<>'regional_aggregate'),
'target_indicators',(select count(*) from fx_macro.indicators where target),
'data_indicators',(select count(*) from public.macro_global_indicators where target and observations>0),
'revisions',(select count(*) from fx_macro.revisions),
'database_bytes',pg_database_size(current_database()),'capacity_bytes',350000000,
'collection_enabled',(select enabled from fx_macro.collection_control where singleton),
'can_retry',coalesce(public.has_permission('jobs.manage'),false),
'jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'last_success',j.last_success,'next_due',j.next_due,'stored',j.stored_rows,'attempts',j.attempts) order by j.series_code),'[]') from fx_macro.jobs j join fx_macro.series s using(series_code) where not j.superseded),
'bis_jobs',(select coalesce(jsonb_agg(jsonb_build_object('mode',mode,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',case when isfinite(next_due) then next_due else null end,'attempts',attempts,'status',last_status) order by mode),'[]') from fx_macro.bis_jobs),
'ecb_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'stored',j.stored_rows,'last_success',j.last_success,'next_due',j.next_due,'status',j.last_status) order by j.series_code),'[]') from fx_macro.ecb_jobs j join fx_macro.series s using(series_code)),
'bls_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series','BLS/bulk/'||year_start,'label','US BLS archive '||year_start||'–'||least(year_end,extract(year from current_date)::int),'state',state,'stored',stored_rows,'last_success',last_success,'next_due',next_due,'attempts',attempts,'status',last_status) order by year_start),'[]') from fx_macro.bls_jobs),
'dol_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series','DOL/weekly-claims','label','US DOL weekly claims','state',state,'stored',stored_rows,'last_success',last_success,'next_due',next_due,'attempts',attempts,'status',last_status)),'[]') from fx_macro.dol_job),
'eurostat_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series','Eurostat/'||group_key,'label','Eurostat '||group_key,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',next_due,'attempts',attempts,'status',last_status) order by group_key),'[]') from fx_macro.eurostat_jobs),
'bls_extra_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series','BLS/extra/'||year_start,'label','US BLS trade prices and wages '||year_start,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',next_due,'attempts',attempts,'status',last_status) order by year_start),'[]') from fx_macro.bls_extra_jobs),
'bis_backfill_windows',(select coalesce(jsonb_agg(jsonb_build_object('series','BIS/window/'||year_start,'label','BIS daily policy archive '||year_start||'–'||year_end,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',case when isfinite(next_due) then next_due else null end,'attempts',attempts,'status',last_status) order by year_start),'[]') from fx_macro.bis_backfill_windows),
'recent_revisions',(select coalesce(jsonb_agg(to_jsonb(x) order by x.detected_at desc),'[]') from (select provider,area,indicator,period,previous_value,new_value,detected_at from fx_macro.revisions order by detected_at desc limit 30)x));
end $function$;
CREATE OR REPLACE FUNCTION fx_macro.admin_retry(p_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare changed boolean:=false;begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
update fx_macro.jobs set next_due=now() where series_code=p_code and not superseded and state='retry' and next_due<=now();changed:=found;
update fx_macro.ecb_jobs set next_due=now() where series_code=p_code and state='retry' and next_due<=now();changed:=changed or found;
update fx_macro.bls_jobs set next_due=now() where 'BLS/bulk/'||year_start=p_code and state='retry' and next_due<=now();changed:=changed or found;
update fx_macro.dol_job set next_due=now() where singleton and p_code='DOL/weekly-claims' and state='retry' and next_due<=now();changed:=changed or found;
update fx_macro.eurostat_jobs set next_due=now() where 'Eurostat/'||group_key=p_code and state='retry' and next_due<=now();changed:=changed or found; update fx_macro.bls_extra_jobs set next_due=now() where 'BLS/extra/'||year_start=p_code and state='retry' and next_due<=now();changed:=changed or found; update fx_macro.bis_backfill_windows set next_due=now() where 'BIS/window/'||year_start=p_code and state='retry' and next_due<=now();return changed or found;
end $function$;
commit;