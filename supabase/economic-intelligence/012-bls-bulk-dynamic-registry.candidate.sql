begin;
-- Preserve the existing observations table and registry. New authorized provider is isolated.
insert into fx_macro.providers(provider,rights_url,attribution) values('BLS','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics; public-domain statistical data; calculated rates labelled') on conflict do nothing;
alter table public.macro_observations drop constraint macro_observations_provider_check;
alter table public.macro_observations add constraint macro_observations_provider_check check(provider in ('BIS','World Bank','ECB','BLS')) not valid;
alter table public.macro_observations validate constraint macro_observations_provider_check;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('BLS','cpi_mom','CUSR0000SA0/mom','monthly','percent','US CPI-U all items, seasonally adjusted, calculated month-on-month percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','cpi_yoy','CUUR0000SA0/yoy','monthly','percent','US CPI-U all items, not seasonally adjusted, calculated year-on-year percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','core_cpi_mom','CUSR0000SA0L1E/mom','monthly','percent','US CPI-U excluding food and energy, seasonally adjusted, calculated month-on-month percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','core_cpi_yoy','CUUR0000SA0L1E/yoy','monthly','percent','US CPI-U excluding food and energy, not seasonally adjusted, calculated year-on-year percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','ppi_mom','WPSFD4/mom','monthly','percent','US PPI final demand, seasonally adjusted, calculated month-on-month percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','ppi_yoy','WPUFD4/yoy','monthly','percent','US PPI final demand, not seasonally adjusted, calculated year-on-year percent','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','nonfarm_payrolls','CES0000000001/delta','monthly','thousands of jobs','US total nonfarm payroll employment, seasonally adjusted, monthly change in thousands','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','average_hourly_earnings','CES0500000003/level','monthly','USD per hour','US private nonfarm employees average hourly earnings, seasonally adjusted, USD per hour','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','employment_change','LNS12000000/delta','monthly','thousands of persons','US civilian household employment, seasonally adjusted, monthly change in thousands','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true),
('BLS','job_vacancies','JTS000000000000000JOL/level','monthly','thousands of jobs','US total nonfarm job openings, seasonally adjusted, thousands','https://www.bls.gov/opub/copyright-information.htm','U.S. Bureau of Labor Statistics',now(),true)
on conflict(provider,indicator) do nothing;
create table fx_macro.bls_input(indicator text primary key references fx_macro.indicators(key),raw_code text not null,transform text not null check(transform in ('mom','yoy','delta','level')));
insert into fx_macro.bls_input values ('cpi_mom','CUSR0000SA0','mom'),
('cpi_yoy','CUUR0000SA0','yoy'),
('core_cpi_mom','CUSR0000SA0L1E','mom'),
('core_cpi_yoy','CUUR0000SA0L1E','yoy'),
('ppi_mom','WPSFD4','mom'),
('ppi_yoy','WPUFD4','yoy'),
('nonfarm_payrolls','CES0000000001','delta'),
('average_hourly_earnings','CES0500000003','level'),
('employment_change','LNS12000000','delta'),
('job_vacancies','JTS000000000000000JOL','level');
create table fx_macro.bls_raw(raw_code text not null,period date not null,value numeric not null check(value>0 and value<1000000000),primary key(raw_code,period));
create table fx_macro.bls_jobs(year_start integer primary key,year_end integer not null check(year_end=year_start+9),state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null default now(),attempts int not null default 0,last_success timestamptz,last_status text,stored_rows int);
insert into fx_macro.bls_jobs(year_start,year_end) values(1999,2008),(2009,2018),(2019,2028);
alter table fx_macro.bls_input enable row level security;
alter table fx_macro.bls_raw enable row level security;
alter table fx_macro.bls_jobs enable row level security;
revoke all on fx_macro.bls_input,fx_macro.bls_raw,fx_macro.bls_jobs from public,anon,authenticated,service_role;
create function fx_macro.import_bls(p_start int) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_macro.bls_jobs%rowtype;h record;b jsonb;codes text[];last_year int;raw_count int;changed int;out_count int;failure text;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-bls-bulk',0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into j from fx_macro.bls_jobs where year_start=p_start;
if not found then raise exception 'Unapproved BLS window';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
last_year:=least(j.year_end,extract(year from current_date)::int);
if last_year<p_start then return '{"status":"not_due"}';end if;
select array_agg(distinct raw_code order by raw_code) into codes from fx_macro.bls_input;
if cardinality(codes)<>10 then raise exception 'Unapproved BLS input set';end if;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_post('https://api.bls.gov/publicAPI/v1/timeseries/data/',jsonb_build_object('seriesid',codes,'startyear',p_start::text,'endyear',last_year::text)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or length(h.content)>2000000 or h.content_type not ilike '%json%' then raise exception 'BLS transport %',h.status;end if;
b:=h.content::jsonb;
if b->>'status' is distinct from 'REQUEST_SUCCEEDED' or jsonb_typeof(b->'Results'->'series') is distinct from 'array' then raise exception 'BLS response status';end if;
if (select count(distinct x->>'seriesID') from jsonb_array_elements(b->'Results'->'series') x)<>cardinality(codes) or jsonb_array_length(b->'Results'->'series')<>cardinality(codes) or exists(select 1 from jsonb_array_elements(b->'Results'->'series') x where not coalesce(x->>'seriesID'=any(codes),false) or jsonb_typeof(x->'data') is distinct from 'array') then raise exception 'BLS response identity';end if;
if exists(select 1 from jsonb_array_elements(b->'Results'->'series') x cross join lateral jsonb_array_elements(x->'data') d where not coalesce(d->>'year'~'^[0-9]{4}$',false) or (d->>'year')::int not between p_start and last_year or not coalesce(d->>'period'~'^M(0[1-9]|1[0-3])$',false) or not coalesce(d->>'value'~'^([0-9]+([.][0-9]+)?|-)$',false)) then raise exception 'BLS invalid observation';end if;
if exists(select 1 from jsonb_array_elements(b->'Results'->'series') x cross join lateral jsonb_array_elements(x->'data') d group by x->>'seriesID',d->>'year',d->>'period' having count(*)>1) then raise exception 'BLS duplicate observation';end if;
if exists(select 1 from jsonb_array_elements(b->'Results'->'series') x where (p_start>=2009 or x->>'seriesID' in ('CUSR0000SA0','CUUR0000SA0','CUSR0000SA0L1E','CUUR0000SA0L1E','CES0000000001','LNS12000000')) and (select count(*) from jsonb_array_elements(x->'data') d where d->>'period'<>'M13' and d->>'value'<>'-')<case when p_start>=2009 and x->>'seriesID' in ('WPSFD4','WPUFD4') then greatest(1,(last_year-p_start)*12-36) else greatest(1,(last_year-p_start)*12-6) end) then raise exception 'BLS incomplete archive';end if;
with incoming as(
select x->>'seriesID' raw_code,make_date((d->>'year')::int,substring(d->>'period',2)::int,1) period,(d->>'value')::numeric value from jsonb_array_elements(b->'Results'->'series') x cross join lateral jsonb_array_elements(x->'data') d where d->>'period'<>'M13' and d->>'value'<>'-'
), upserted as(
insert into fx_macro.bls_raw(raw_code,period,value) select raw_code,period,value from incoming where period<=current_date on conflict(raw_code,period) do update set value=excluded.value where bls_raw.value is distinct from excluded.value returning 1
) select count(*) into raw_count from incoming;
-- Recalculate only real, exact reference-period comparisons. No interpolation across missing months.
with calculated as materialized(
 select m.indicator,s.series_code,s.unit,a.period,case m.transform when 'level' then a.value when 'delta' then a.value-z.value else round(100*(a.value/z.value-1),6) end value
 from fx_macro.bls_input m join fx_macro.series s on s.provider='BLS' and s.indicator=m.indicator and s.enabled and s.metadata_checked_at is not null join fx_macro.bls_raw a on a.raw_code=m.raw_code
 left join fx_macro.bls_raw z on z.raw_code=a.raw_code and z.period=(a.period-case when m.transform='yoy' then interval '1 year' else interval '1 month' end)::date
 where a.period>=date '2000-01-01' and (m.transform='level' or z.value is not null)
), audit as(
 insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
 select 'BLS','US',c.indicator,c.period,o.value,c.value,o.source_updated,null from calculated c join public.macro_observations o on o.provider='BLS' and o.area='US' and o.indicator=c.indicator and o.period=c.period where o.value is distinct from c.value returning 1
), upserted as(
 insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series)
 select 'BLS','US',indicator,period,value,'monthly',unit,series_code from calculated
 on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,fetched_at=now() where (macro_observations.value,macro_observations.unit,macro_observations.source_series) is distinct from (excluded.value,excluded.unit,excluded.source_series) returning 1
) select count(*) into changed from upserted;
select count(*) into out_count from public.macro_observations where provider='BLS';
update fx_macro.bls_jobs set state='success',attempts=0,last_success=now(),last_status='success',stored_rows=raw_count,next_due=now()+case when j.year_end>=extract(year from current_date)::int then interval '1 day' else interval '90 days' end where year_start=p_start;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values('BLS/bulk',p_start,last_year,'success',raw_count,out_count,changed,length(h.content));
return jsonb_build_object('status','success','start',p_start,'end',last_year,'raw',raw_count,'total_bls_observations',out_count,'changed',changed);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.bls_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where year_start=p_start;
insert into fx_macro.runs(series_code,year_start,year_end,status) values('BLS/bulk',p_start,last_year,'retry');
return jsonb_build_object('status','retry','start',p_start,'reason',failure);
end;end $fn$;
create function fx_macro.run_bls_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare y int;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
y:=1999+10*((extract(year from current_date)::int-1999)/10);
insert into fx_macro.bls_jobs(year_start,year_end) values(y,y+9) on conflict do nothing;
select year_start into y from fx_macro.bls_jobs where next_due<=now() order by next_due,year_start desc limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_bls(y);end $fn$;
revoke all on function fx_macro.import_bls(int),fx_macro.run_bls_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-bls-isolated','23 * * * *','select fx_macro.run_bls_due();');
-- Choose one reviewed compatible series per indicator using registry and observed coverage, not provider name exceptions.
create or replace view public.macro_global_indicators with(security_invoker=true) as
select i.key,i.label,i.category,i.target,s.series_label,s.frequency,s.unit,s.rights_url,s.source_organization,coalesce(s.observations,0) observations,coalesce(s.economies,0) economies,s.first_period,s.last_period
from fx_macro.indicators i left join lateral (
select m.series_label,m.frequency,m.unit,m.rights_url,m.source_organization,o.observations,o.economies,o.first_period,o.last_period
from fx_macro.series m left join (select provider,indicator,frequency,unit,source_series,count(*) observations,count(distinct area) economies,min(period) first_period,max(period) last_period from public.macro_observations where source_series is not null group by provider,indicator,frequency,unit,source_series) o
on o.provider=m.provider and o.indicator=m.indicator and o.frequency=m.frequency and o.unit=m.unit and o.source_series=m.series_code
where m.indicator=case when i.key='policy_rate' then 'policy_rate_monthly' else i.key end and m.enabled and m.metadata_checked_at is not null
order by coalesce(o.economies,0) desc,coalesce(o.observations,0) desc,m.provider,m.series_code limit 1
) s on true where i.key<>'policy_rate_monthly';
create or replace function public.macro_global_history(p_areas text,p_indicator text,p_start date,p_end date)
returns table(area text,period date,value numeric,frequency text,unit text,source_series text,source_updated date,published_at timestamptz,series_label text,rights_url text,source_organization text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare areas text[];selected_indicator text;selected_provider text;selected_code text;selected_frequency text;selected_unit text;
begin
if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
areas:=string_to_array(p_areas,',');
if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
selected_indicator:=case when p_indicator='policy_rate' then 'policy_rate_monthly' else p_indicator end;
select m.provider,m.series_code,m.frequency,m.unit into selected_provider,selected_code,selected_frequency,selected_unit
from fx_macro.series m left join lateral(select count(*) observations,count(distinct o.area) economies from public.macro_observations o where o.provider=m.provider and o.indicator=m.indicator and o.frequency=m.frequency and o.unit=m.unit and o.source_series=m.series_code) z on true
where m.indicator=selected_indicator and m.enabled and m.metadata_checked_at is not null order by z.economies desc,z.observations desc,m.provider,m.series_code limit 1;
return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
where o.provider=selected_provider and o.source_series=selected_code and o.frequency=selected_frequency and o.unit=selected_unit and o.indicator=selected_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $fn$;
create or replace view public.macro_global_economies with(security_invoker=true) as
select e.area,e.iso3,e.label,e.kind,e.region,e.currency,coalesce(o.observations,0) observations from fx_macro.economies e left join(select area,count(*) observations from public.macro_observations where source_series is not null group by area)o on o.area=e.area;
commit;