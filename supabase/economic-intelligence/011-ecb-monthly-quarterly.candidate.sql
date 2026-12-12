begin;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('ECB','money_m1','BSI.M.U2.Y.V.M10.X.1.U2.2300.Z01.E','monthly','millions of EUR','Euro area M1 outstanding stocks, working-day and seasonally adjusted','https://data.ecb.europa.eu/data/datasets/BSI/BSI.M.U2.Y.V.M10.X.1.U2.2300.Z01.E','European Central Bank',now(),true),
('ECB','money_m2','BSI.M.U2.Y.V.M20.X.1.U2.2300.Z01.E','monthly','millions of EUR','Euro area M2 outstanding stocks, working-day and seasonally adjusted','https://data.ecb.europa.eu/data/datasets/BSI/BSI.M.U2.Y.V.M20.X.1.U2.2300.Z01.E','European Central Bank',now(),true),
('ECB','money_m3','BSI.M.U2.Y.V.M30.X.1.U2.2300.Z01.E','monthly','millions of EUR','Euro area M3 outstanding stocks, working-day and seasonally adjusted','https://data.ecb.europa.eu/data/datasets/BSI/BSI.M.U2.Y.V.M30.X.1.U2.2300.Z01.E','European Central Bank',now(),true),
('ECB','quarterly_gdp_growth','MNA.Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1','quarterly','quarter-on-quarter percent','Euro area 21 (fixed 2026 composition), real GDP volume, calendar and seasonally adjusted, quarter-on-quarter growth','https://data.ecb.europa.eu/data/datasets/MNA/MNA.Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1','European Central Bank',now(),true)
on conflict(provider,indicator) do nothing;
insert into fx_macro.ecb_jobs(series_code) select series_code from fx_macro.series where provider='ECB' and series_code in ('BSI.M.U2.Y.V.M10.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M20.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M30.X.1.U2.2300.Z01.E','MNA.Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1') and enabled on conflict do nothing;
create function fx_macro.import_ecb_periodic(p_group text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare keys text[];base_url text;expected_freq text;expected_area text;freq text;date_pattern text;min_initial int;min_increment int;min_rows int;max_age int;lookback interval;start_date date;start_code text;full_archive boolean;all_ready boolean;last_period date;due timestamptz;m fx_macro.series%rowtype;h record;lines text[];header text[];ki int;di int;vi int;fi int;ai int;raw_n int;n int;nd int;earliest date;latest date;lo numeric;hi numeric;changed int;results jsonb:='[]';failure text;
begin
if p_group='money' then
 keys:=array['BSI.M.U2.Y.V.M10.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M20.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M30.X.1.U2.2300.Z01.E'];
 base_url:='https://data-api.ecb.europa.eu/service/data/BSI/M.U2.Y.V.M10+M20+M30.X.1.U2.2300.Z01.E';expected_freq:='M';expected_area:='U2';freq:='monthly';date_pattern:='^[0-9]{4}-(0[1-9]|1[0-2])$';min_initial:=250;min_increment:=12;max_age:=120;lookback:=interval '24 months';
elsif p_group='gdp' then
 keys:=array['MNA.Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1'];
 base_url:='https://data-api.ecb.europa.eu/service/data/MNA/Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1';expected_freq:='Q';expected_area:='I10';freq:='quarterly';date_pattern:='^[0-9]{4}-Q[1-4]$';min_initial:=100;min_increment:=8;max_age:=240;lookback:=interval '4 years';
else raise exception 'Unapproved ECB group';end if;
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-ecb-periodic:'||p_group,0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
if (select count(*) from fx_macro.series s join fx_macro.ecb_jobs j using(series_code) where s.provider='ECB' and s.series_code=any(keys) and s.enabled and s.metadata_checked_at is not null and s.frequency=freq)<>cardinality(keys) then raise exception 'Missing approved ECB mapping';end if;
select bool_and(last_success is not null and latest_period is not null),min(latest_period),min(next_due) into all_ready,last_period,due from fx_macro.ecb_jobs where series_code=any(keys);
if due>now() then return '{"status":"not_due"}';end if;
full_archive:=not coalesce(all_ready,false) or extract(day from current_date)=1;
if full_archive then start_date:=date '1999-01-01';min_rows:=min_initial;
else start_date:=greatest(date '1999-01-01',(last_period-lookback)::date);min_rows:=min_increment;end if;
if expected_freq='M' then start_code:=to_char(start_date,'YYYY-MM');else start_code:=to_char(start_date,'YYYY')||'-Q'||extract(quarter from start_date)::int;end if;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_get(base_url||'?format=csvdata&startPeriod='||start_code||'&detail=dataonly');
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or length(h.content)>1000000 or h.content_type not ilike '%csv%' then raise exception 'ECB transport %',h.status;end if;
lines:=string_to_array(trim(trailing E'\n' from replace(h.content,E'\r','')),E'\n');
header:=string_to_array(lines[1],',');
ki:=array_position(header,'KEY');di:=array_position(header,'TIME_PERIOD');vi:=array_position(header,'OBS_VALUE');fi:=array_position(header,'FREQ');ai:=array_position(header,'REF_AREA');
if ki is null or di is null or vi is null or fi is null or ai is null or cardinality(lines)<2 or cardinality(lines)>5000 then raise exception 'ECB CSV shape';end if;
if exists(select 1 from unnest(lines[2:]) line cross join lateral (select string_to_array(line,',') c) z where cardinality(c)<>cardinality(header) or not coalesce(c[ki]=any(keys),false) or c[fi] is distinct from expected_freq or c[ai] is distinct from expected_area or not coalesce(c[di]~date_pattern,false) or coalesce(c[vi],'')!~'^([+-]?[0-9]+([.][0-9]+)?([Ee][+-]?[0-9]+)?)?$') then raise exception 'ECB CSV row identity or type';end if;
for m in select * from fx_macro.series where provider='ECB' and series_code=any(keys) and enabled order by series_code loop
select count(*) into raw_n from unnest(lines[2:]) line cross join lateral (select string_to_array(line,',') c) z where c[ki]=m.series_code;
with incoming as materialized (
 select case when expected_freq='M' then (c[di]||'-01')::date else make_date(left(c[di],4)::int,(right(c[di],1)::int-1)*3+1,1) end period,c[vi]::numeric value
 from unnest(lines[2:]) line cross join lateral (select string_to_array(line,',') c) z where c[ki]=m.series_code and coalesce(c[vi],'')<>''
) select count(*),count(distinct period),min(period),max(period),min(value),max(value) into n,nd,earliest,latest,lo,hi from incoming;
if n<>nd or n<min_rows or earliest<start_date or latest>current_date or latest<current_date-max_age or (full_archive and earliest>date '2000-01-01') or (expected_freq='M' and (lo<0 or hi>10000000000)) or (expected_freq='Q' and (lo< -100 or hi>100)) then raise exception 'ECB completeness or bounds %',m.series_code;end if;
with incoming as materialized (
 select case when expected_freq='M' then (c[di]||'-01')::date else make_date(left(c[di],4)::int,(right(c[di],1)::int-1)*3+1,1) end period,c[vi]::numeric value
 from unnest(lines[2:]) line cross join lateral (select string_to_array(line,',') c) z where c[ki]=m.series_code and coalesce(c[vi],'')<>''
), audit as (
 insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
 select 'ECB','XM',m.indicator,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o on o.provider='ECB' and o.area='XM' and o.indicator=m.indicator and o.period=i.period where o.value is distinct from i.value returning 1
), upserted as (
 insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series)
 select 'ECB','XM',m.indicator,i.period,i.value,m.frequency,m.unit,m.series_code from incoming i
 on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,fetched_at=now()
 where (macro_observations.value,macro_observations.frequency,macro_observations.unit,macro_observations.source_series) is distinct from (excluded.value,excluded.frequency,excluded.unit,excluded.source_series) returning 1
) select count(*) into changed from upserted;
update fx_macro.ecb_jobs set state='success',attempts=0,last_success=now(),last_status='success',stored_rows=(select count(*) from public.macro_observations where provider='ECB' and area='XM' and indicator=m.indicator),latest_period=greatest(latest_period,latest),next_due=now()+interval '1 day' where series_code=m.series_code;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(m.series_code,extract(year from start_date)::int,extract(year from current_date)::int,'success',raw_n,n,changed,case when m.series_code=keys[1] then length(h.content) else 0 end);
results:=results||jsonb_build_array(jsonb_build_object('indicator',m.indicator,'stored',n,'changed',changed,'earliest',earliest,'latest',latest));
end loop;
return jsonb_build_object('status','success','group',p_group,'series',results);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.ecb_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where series_code=any(keys);
insert into fx_macro.runs(series_code,status) select k,'retry' from unnest(keys) k;
return jsonb_build_object('status','retry','group',p_group,'reason',failure);
end;end $fn$;
revoke all on function fx_macro.import_ecb_periodic(text) from public,anon,authenticated,service_role;
create or replace function fx_macro.run_ecb_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare k text;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select series_code into k from fx_macro.ecb_jobs where next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
if k in ('BSI.M.U2.Y.V.M10.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M20.X.1.U2.2300.Z01.E','BSI.M.U2.Y.V.M30.X.1.U2.2300.Z01.E') then return fx_macro.import_ecb_periodic('money');end if;
if k='MNA.Q.Y.I10.W2.S1.S1.B.B1GQ._Z._Z._Z.EUR.LR.G1' then return fx_macro.import_ecb_periodic('gdp');end if;
return fx_macro.import_ecb(k);end $fn$;
revoke all on function fx_macro.run_ecb_due() from public,anon,authenticated,service_role;
create or replace view public.macro_global_indicators with(security_invoker=true) as
select i.key,i.label,i.category,i.target,s.series_label,s.frequency,s.unit,s.rights_url,s.source_organization,
coalesce(o.observations,0) observations,coalesce(o.economies,0) economies,o.first_period,o.last_period
from fx_macro.indicators i left join fx_macro.series s on s.indicator=(case when i.key='policy_rate' then 'policy_rate_monthly' else i.key end)
and s.provider=(case when i.key in ('policy_rate','policy_rate_monthly') then 'BIS' when i.key in ('deposit_rate','lending_facility_rate','bond_yield_2y','bond_yield_10y','bond_yield_spread','money_m1','money_m2','money_m3','quarterly_gdp_growth') then 'ECB' else 'World Bank' end) and s.enabled and s.metadata_checked_at is not null
left join (select provider,indicator,frequency,source_series,count(*) observations,count(distinct area) economies,min(period) first_period,max(period) last_period from public.macro_observations where source_series is not null group by provider,indicator,frequency,source_series) o on o.indicator=s.indicator and o.provider=s.provider and o.frequency=s.frequency and o.source_series=s.series_code
where i.key<>'policy_rate_monthly';
create or replace view public.macro_global_economies with(security_invoker=true) as
select e.area,e.iso3,e.label,e.kind,e.region,e.currency,coalesce(o.observations,0) observations
from fx_macro.economies e left join (select area,count(*) observations from public.macro_observations where source_series is not null and provider in ('World Bank','BIS','ECB') group by area) o on o.area=e.area;
create or replace function public.macro_global_history(p_areas text,p_indicator text,p_start date,p_end date)
returns table(area text,period date,value numeric,frequency text,unit text,source_series text,source_updated date,published_at timestamptz,series_label text,rights_url text,source_organization text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare areas text[];selected_indicator text;selected_provider text;selected_frequency text;
begin
 if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
 areas:=string_to_array(p_areas,',');
 if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
 selected_indicator:=case when p_indicator='policy_rate' then 'policy_rate_monthly' else p_indicator end;
 selected_provider:=case when p_indicator in ('policy_rate','policy_rate_monthly') then 'BIS' when p_indicator in ('deposit_rate','lending_facility_rate','bond_yield_2y','bond_yield_10y','bond_yield_spread','money_m1','money_m2','money_m3','quarterly_gdp_growth') then 'ECB' else 'World Bank' end;
 select s.frequency into selected_frequency from fx_macro.series s where s.provider=selected_provider and s.indicator=selected_indicator and s.enabled and s.metadata_checked_at is not null;
 return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization
 from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
 where o.provider=selected_provider and o.frequency=selected_frequency and o.indicator=selected_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $fn$;

create or replace function fx_macro.admin_retry(p_code text) returns boolean language plpgsql security definer set search_path=pg_catalog as $fn$
declare wdi_changed boolean;begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
update fx_macro.jobs set next_due=now() where series_code=p_code and not superseded and state='retry' and next_due<=now();wdi_changed:=found;
update fx_macro.ecb_jobs set next_due=now() where series_code=p_code and state='retry' and next_due<=now();
return wdi_changed or found;end $fn$;
revoke all on function fx_macro.admin_retry(text) from public,anon;
commit;