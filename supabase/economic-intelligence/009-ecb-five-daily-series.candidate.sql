begin;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('ECB','deposit_rate','FM.D.U2.EUR.4F.KR.DFR.LEV','daily','percent','ECB deposit facility rate, daily','https://data.ecb.europa.eu/data/datasets/FM/FM.D.U2.EUR.4F.KR.DFR.LEV','European Central Bank',now(),true),
('ECB','lending_facility_rate','FM.D.U2.EUR.4F.KR.MLFR.LEV','daily','percent','ECB marginal lending facility rate, daily','https://data.ecb.europa.eu/data/datasets/FM/FM.D.U2.EUR.4F.KR.MLFR.LEV','European Central Bank',now(),true),
('ECB','bond_yield_2y','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_2Y','daily','percent','Euro area AAA government bond yield curve — 2-year spot rate','https://data.ecb.europa.eu/data/datasets/YC/YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_2Y','European Central Bank',now(),true),
('ECB','bond_yield_10y','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_10Y','daily','percent','Euro area AAA government bond yield curve — 10-year spot rate','https://data.ecb.europa.eu/data/datasets/YC/YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_10Y','European Central Bank',now(),true),
('ECB','bond_yield_spread','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SRS_10Y_2Y','daily','percentage points','Euro area AAA government bond yield curve — 10-year minus 2-year spot-rate spread','https://data.ecb.europa.eu/data/datasets/YC/YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SRS_10Y_2Y','European Central Bank',now(),true)
on conflict(provider,indicator) do nothing;
create table fx_macro.ecb_jobs(series_code text primary key,next_due timestamptz not null default now(),state text not null default 'pending' check(state in ('pending','success','retry')),attempts integer not null default 0,last_success timestamptz,last_status text,stored_rows integer,latest_period date);
alter table fx_macro.ecb_jobs enable row level security;
revoke all on fx_macro.ecb_jobs from public,anon,authenticated,service_role;
insert into fx_macro.ecb_jobs(series_code) select series_code from fx_macro.series where provider='ECB' and enabled;
create function fx_macro.import_ecb(p_code text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare m fx_macro.series%rowtype;j fx_macro.ecb_jobs%rowtype;h record;url text;start_date date;data_lines text[];header text[];key_idx int;date_idx int;value_idx int;freq_idx int;area_idx int;raw int;valid int;changed int;latest date;earliest date;failure text;expected_frequency text;full_import boolean;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-ecb:'||p_code,0)) then return '{"status":"busy"}';end if;
select * into m from fx_macro.series where provider='ECB' and series_code=p_code and enabled and metadata_checked_at is not null;
select * into j from fx_macro.ecb_jobs where series_code=p_code;
if m.series_code is null or j.series_code is null or p_code not in ('FM.D.U2.EUR.4F.KR.DFR.LEV','FM.D.U2.EUR.4F.KR.MLFR.LEV','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_2Y','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SR_10Y','YC.B.U2.EUR.4F.G_N_A.SV_C_YM.SRS_10Y_2Y') then raise exception 'Unapproved ECB series';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
full_import:=j.last_success is null;
start_date:=case when full_import then date '1999-01-01' else greatest(date '1999-01-01',j.latest_period-14) end;
expected_frequency:=case when p_code like 'FM.D.%' then 'D' else 'B' end;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
url:='https://data-api.ecb.europa.eu/service/data/'||split_part(p_code,'.',1)||'/'||substr(p_code,strpos(p_code,'.')+1)||'?format=csvdata&startPeriod='||start_date||'&detail=dataonly';
select * into h from fx_calendar_transport.http_get(url);
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or length(h.content)>2000000 or h.content_type not ilike '%csv%' then raise exception 'ECB transport %',h.status;end if;
data_lines:=string_to_array(trim(trailing E'\n' from replace(h.content,E'\r','')),E'\n');
header:=string_to_array(data_lines[1],',');
key_idx:=array_position(header,'KEY');date_idx:=array_position(header,'TIME_PERIOD');value_idx:=array_position(header,'OBS_VALUE');freq_idx:=array_position(header,'FREQ');area_idx:=array_position(header,'REF_AREA');
if key_idx is null or date_idx is null or value_idx is null or freq_idx is null or area_idx is null then raise exception 'ECB CSV header';end if;
raw:=cardinality(data_lines)-1;
if raw<1 or raw>15000 or (full_import and raw<4000) then raise exception 'ECB incomplete archive';end if;
-- dataonly CSV has unquoted scalar keys, dates and observations. Unknown quoting/fields fail closed.
if exists(select 1 from unnest(data_lines[2:]) line cross join lateral (select string_to_array(line,',') c) z where cardinality(c)<>cardinality(header) or c[key_idx] is distinct from p_code or c[freq_idx] is distinct from expected_frequency or c[area_idx] is distinct from 'U2' or c[date_idx]!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or c[date_idx]::date not between start_date and current_date or coalesce(c[value_idx],'')!~'^(-?[0-9]+([.][0-9]+)?)?$') then raise exception 'ECB row identity or type';end if;
with incoming as materialized (
 select c[date_idx]::date period,c[value_idx]::numeric value
 from unnest(data_lines[2:]) line cross join lateral (select string_to_array(line,',') c) z
 where coalesce(c[value_idx],'')<>''
), stats as (
 select count(*) n,min(period) earliest,max(period) latest,count(distinct period) distinct_periods,min(value) lo,max(value) hi from incoming
), audit as (
 insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
 select 'ECB','XM',m.indicator,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o on o.provider='ECB' and o.area='XM' and o.indicator=m.indicator and o.period=i.period where o.value is distinct from i.value and (select n=distinct_periods and lo>=-100 and hi<=100 from stats)
 returning 1
), upserted as (
 insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series)
 select 'ECB','XM',m.indicator,i.period,i.value,'daily',m.unit,p_code from incoming i where (select n=distinct_periods and lo>=-100 and hi<=100 from stats)
 on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,fetched_at=now()
 where (macro_observations.value,macro_observations.frequency,macro_observations.unit,macro_observations.source_series) is distinct from (excluded.value,excluded.frequency,excluded.unit,excluded.source_series) returning 1
) select n,stats.earliest,stats.latest,(select count(*) from upserted) into valid,earliest,latest,changed from stats where n=distinct_periods and lo>=-100 and hi<=100;
if valid is null or valid<1 or (full_import and (valid<4000 or earliest>date '2005-01-01')) or latest<current_date-14 then raise exception 'ECB historical completeness or freshness';end if;
update fx_macro.ecb_jobs set state='success',attempts=0,last_success=now(),last_status='success',stored_rows=(select count(*) from public.macro_observations where provider='ECB' and area='XM' and indicator=m.indicator),latest_period=greatest(j.latest_period,latest),next_due=now()+interval '1 day' where series_code=p_code;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(p_code,extract(year from start_date)::int,extract(year from current_date)::int,'success',raw,valid,changed,length(h.content));
return jsonb_build_object('status','success','series',p_code,'stored',valid,'changed',changed,'earliest',earliest,'latest',latest);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.ecb_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where series_code=p_code;
insert into fx_macro.runs(series_code,status) values(p_code,'retry');
return jsonb_build_object('status','retry','series',p_code,'reason',failure);
end;end $fn$;
create function fx_macro.run_ecb_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare k text;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select series_code into k from fx_macro.ecb_jobs where next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_ecb(k);end $fn$;
revoke all on function fx_macro.import_ecb(text),fx_macro.run_ecb_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-ecb-isolated','11 * * * *','select fx_macro.run_ecb_due();');
commit;