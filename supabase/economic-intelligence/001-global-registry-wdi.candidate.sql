begin;
create schema if not exists fx_macro;
revoke all on schema fx_macro from public,anon,authenticated,service_role;
create table fx_macro.indicators(key text primary key,label text not null,category text not null,target boolean not null default true);
insert into fx_macro.indicators values ('nominal_gdp','Nominal GDP','growth',true),
('real_gdp','Real GDP','growth',true),
('gdp_growth','Annual GDP growth','growth',true),
('quarterly_gdp_growth','Quarterly GDP growth','growth',true),
('gdp_per_capita','GDP per capita','growth',true),
('industrial_production','Industrial production','growth',true),
('manufacturing_production','Manufacturing production','growth',true),
('capacity_utilization','Capacity utilization','growth',true),
('manufacturing_pmi','Manufacturing PMI','growth',true),
('services_pmi','Services PMI','growth',true),
('composite_pmi','Composite PMI','growth',true),
('business_confidence','Business confidence','growth',true),
('cpi_yoy','Headline CPI YoY','prices',true),
('cpi_mom','Headline CPI MoM','prices',true),
('core_cpi_yoy','Core CPI YoY','prices',true),
('core_cpi_mom','Core CPI MoM','prices',true),
('ppi_yoy','Producer Price Index YoY','prices',true),
('ppi_mom','Producer Price Index MoM','prices',true),
('gdp_deflator','GDP deflator','prices',true),
('pce_yoy','PCE inflation YoY','prices',true),
('core_pce_yoy','Core PCE inflation YoY','prices',true),
('import_price_inflation','Import price inflation','prices',true),
('export_price_inflation','Export price inflation','prices',true),
('inflation_expectations','Inflation expectations','prices',true),
('unemployment','Unemployment rate','labour_consumers',true),
('employment_change','Employment change','labour_consumers',true),
('labour_participation','Labour force participation','labour_consumers',true),
('nonfarm_payrolls','Nonfarm payrolls','labour_consumers',true),
('initial_claims','Initial jobless claims','labour_consumers',true),
('continuing_claims','Continuing jobless claims','labour_consumers',true),
('average_hourly_earnings','Average hourly earnings','labour_consumers',true),
('wage_growth','Wage growth','labour_consumers',true),
('job_vacancies','Job vacancies','labour_consumers',true),
('consumer_confidence','Consumer confidence','labour_consumers',true),
('retail_sales_mom','Retail sales MoM','labour_consumers',true),
('retail_sales_yoy','Retail sales YoY','labour_consumers',true),
('household_consumption_growth','Household consumption growth','labour_consumers',true),
('personal_income','Personal income','labour_consumers',true),
('policy_rate','Central bank policy rate','monetary_credit',true),
('deposit_rate','Deposit facility rate','monetary_credit',true),
('lending_facility_rate','Lending facility rate','monetary_credit',true),
('central_bank_balance_sheet','Central bank balance sheet','monetary_credit',true),
('money_m1','M1 money supply','monetary_credit',true),
('money_m2','M2 money supply','monetary_credit',true),
('money_m3','M3 money supply','monetary_credit',true),
('private_credit_growth','Private-sector credit growth','monetary_credit',true),
('bank_lending_growth','Bank lending growth','monetary_credit',true),
('bond_yield_2y','Two-year government bond yield','monetary_credit',true),
('bond_yield_10y','Ten-year government bond yield','monetary_credit',true),
('bond_yield_spread','Government bond yield spread','monetary_credit',true),
('trade_balance','Trade balance','trade_fiscal_housing',true),
('exports','Exports','trade_fiscal_housing',true),
('imports','Imports','trade_fiscal_housing',true),
('current_account','Current account balance','trade_fiscal_housing',true),
('fx_reserves','Foreign exchange reserves','trade_fiscal_housing',true),
('government_debt_gdp','Government debt to GDP','trade_fiscal_housing',true),
('budget_balance','Government budget balance','trade_fiscal_housing',true),
('government_revenue','Government revenue','trade_fiscal_housing',true),
('government_expenditure','Government expenditure','trade_fiscal_housing',true),
('fdi','Foreign direct investment','trade_fiscal_housing',true),
('house_price_index','House price index','trade_fiscal_housing',true),
('building_permits','Building permits','trade_fiscal_housing',true),
('housing_starts','Housing starts','trade_fiscal_housing',true),
('inflation','Annual-average consumer price inflation (not monthly YoY)','prices',false);
create table fx_macro.economies(area text primary key,iso3 text unique not null,label text not null,kind text not null check(kind in ('economy','territory_or_special_economy','regional_aggregate','economic_union')),region text,currency text);
insert into fx_macro.economies values
('US','USA','United States','economy','North America','USD'),('XM','EMU','Euro area','economic_union','Europe','EUR'),('GB','GBR','United Kingdom','economy','Europe','GBP'),('JP','JPN','Japan','economy','East Asia','JPY'),('CH','CHE','Switzerland','economy','Europe','CHF'),('CA','CAN','Canada','economy','North America','CAD'),('AU','AUS','Australia','economy','Oceania','AUD'),('NZ','NZL','New Zealand','economy','Oceania','NZD'),('CN','CHN','China','economy','East Asia','CNY');
create table fx_macro.providers(provider text primary key,rights_url text not null,attribution text not null);
insert into fx_macro.providers values ('World Bank','https://www.worldbank.org/ext/en/legal/terms-conditions/datasets','World Bank, World Development Indicators (CC BY 4.0; individual series source attribution)'),('BIS','https://www.bis.org/terms_conditions.htm','Bank for International Settlements'),('ECB','https://www.ecb.europa.eu/home/disclaimer/html/index.en.html','European Central Bank');
create table fx_macro.series(provider text not null references fx_macro.providers,indicator text not null references fx_macro.indicators,series_code text not null,frequency text not null check(frequency in ('annual','quarterly','monthly','weekly','daily','event')),unit text not null,series_label text not null,rights_url text not null,source_organization text,metadata_checked_at timestamptz,enabled boolean not null default false,primary key(provider,indicator),unique(provider,series_code));
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,enabled) values ('World Bank','nominal_gdp','NY.GDP.MKTP.CD','annual','current USD','GDP (current US$)','https://data.worldbank.org/indicator/NY.GDP.MKTP.CD',true),
('World Bank','real_gdp','NY.GDP.MKTP.KD','annual','constant 2015 USD','GDP (constant 2015 US$)','https://data.worldbank.org/indicator/NY.GDP.MKTP.KD',true),
('World Bank','gdp_growth','NY.GDP.MKTP.KD.ZG','annual','annual percent','GDP growth (annual %)','https://data.worldbank.org/indicator/NY.GDP.MKTP.KD.ZG',true),
('World Bank','gdp_per_capita','NY.GDP.PCAP.CD','annual','current USD per person','GDP per capita (current US$)','https://data.worldbank.org/indicator/NY.GDP.PCAP.CD',true),
('World Bank','inflation','FP.CPI.TOTL.ZG','annual','annual percent','Inflation, consumer prices (annual %)','https://data.worldbank.org/indicator/FP.CPI.TOTL.ZG',true),
('World Bank','gdp_deflator','NY.GDP.DEFL.KD.ZG','annual','annual percent','Inflation, GDP deflator (annual %)','https://data.worldbank.org/indicator/NY.GDP.DEFL.KD.ZG',true),
('World Bank','unemployment','SL.UEM.TOTL.ZS','annual','percent of labour force','Unemployment, total (% of total labor force) (modeled ILO estimate)','https://data.worldbank.org/indicator/SL.UEM.TOTL.ZS',true),
('World Bank','labour_participation','SL.TLF.CACT.ZS','annual','percent of population age 15+','Labor force participation rate, total (% of total population ages 15+) (modeled ILO estimate)','https://data.worldbank.org/indicator/SL.TLF.CACT.ZS',true),
('World Bank','exports','NE.EXP.GNFS.CD','annual','current USD','Exports of goods and services (current US$)','https://data.worldbank.org/indicator/NE.EXP.GNFS.CD',true),
('World Bank','fdi','BX.KLT.DINV.CD.WD','annual','current USD','Foreign direct investment, net inflows (BoP, current US$)','https://data.worldbank.org/indicator/BX.KLT.DINV.CD.WD',true);
alter table public.macro_observations drop constraint macro_observations_area_check,drop constraint macro_observations_indicator_check,drop constraint macro_observations_value_check;
alter table public.macro_observations add constraint macro_observations_area_format check(area~'^[A-Z0-9]{2,3}$'),add constraint macro_observations_indicator_format check(indicator~'^[a-z][a-z0-9_]{1,63}$'),add constraint macro_observations_finite_value check(value not in ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric) and abs(value)<=1e30);
alter table public.macro_observations add column frequency text check(frequency in ('annual','quarterly','monthly','weekly','daily','event')),add column unit text,add column source_series text,add column source_updated date,add column published_at timestamptz;
create table fx_macro.revisions(provider text,area text,indicator text,period date,previous_value numeric not null,new_value numeric not null,detected_at timestamptz not null default now(),previous_source_updated date,new_source_updated date,primary key(provider,area,indicator,period,detected_at));
create table fx_macro.jobs(series_code text not null,year_start int not null,year_end int not null,next_due timestamptz not null default now(),state text not null default 'pending' check(state in ('pending','success','retry')),attempts int not null default 0,last_success timestamptz,last_status text,raw_rows int,stored_rows int,source_updated date,primary key(series_code,year_start,year_end),check(year_start>=1960 and year_end>=year_start and year_end-year_start<=5));
create table fx_macro.runs(id bigint generated always as identity primary key,series_code text not null,year_start int,year_end int,ran_at timestamptz not null default now(),status text not null,raw_rows int,stored_rows int,changed_rows int,bytes int);
alter table fx_macro.indicators enable row level security;alter table fx_macro.economies enable row level security;alter table fx_macro.providers enable row level security;alter table fx_macro.series enable row level security;alter table fx_macro.revisions enable row level security;alter table fx_macro.jobs enable row level security;alter table fx_macro.runs enable row level security;
revoke all on all tables in schema fx_macro from public,anon,authenticated,service_role;
create function fx_macro.import_economies() returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare h record;j jsonb;n int;
begin
select * into h from fx_calendar_transport.http_get('https://api.worldbank.org/v2/country?format=json&per_page=400');
if h.status<>200 or length(h.content)>300000 then raise exception 'Country registry transport';end if;
j:=h.content::jsonb;
if jsonb_typeof(j->1)<>'array' or (j->0->>'pages')::int<>1 or jsonb_array_length(j->1)<250 then raise exception 'Incomplete country registry';end if;
insert into fx_macro.economies(area,iso3,label,kind,region)
select case when x->>'id'='EMU' then 'XM' when x->'region'->>'value'='Aggregates' then x->>'id' else x->>'iso2Code' end,x->>'id',x->>'name',
case when x->>'id'='EMU' then 'economic_union' when x->'region'->>'value'='Aggregates' then 'regional_aggregate' when x->>'id' in ('ABW','ASM','BMU','CHI','CUW','CYM','FRO','GIB','GRL','GUM','HKG','IMN','MAC','MAF','MNP','NCL','PRI','PYF','SXM','TCA','VGB','VIR','XKX','PSE') then 'territory_or_special_economy' else 'economy' end,x->'region'->>'value'
from jsonb_array_elements(j->1) x where x->>'id'~'^[A-Z0-9]{3}$' and x->>'iso2Code'~'^[A-Z0-9]{2}$'
on conflict(iso3) do update set label=excluded.label,kind=excluded.kind,region=excluded.region;
get diagnostics n=row_count;return n;end $fn$;
create function fx_macro.import_wdi(p_code text,p_start int,p_end int) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare m fx_macro.series%rowtype;h record;j jsonb;v jsonb;url text;n int;changed int;raw int;last_update date;body_bytes int;failure text;
begin
if not pg_try_advisory_xact_lock(hashtextextended('macro-wdi:'||p_code||':'||p_start||':'||p_end,0)) then return '{"status":"busy"}';end if;
select * into m from fx_macro.series where provider='World Bank' and series_code=p_code and enabled;
if not found or not exists(select 1 from fx_macro.jobs where series_code=p_code and year_start=p_start and year_end=p_end) then raise exception 'Unapproved series/window';end if;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
if m.metadata_checked_at is null then
 select * into h from fx_calendar_transport.http_get('https://api.worldbank.org/v2/indicator/'||p_code||'?format=json');
 if h.status<>200 or length(h.content)>50000 then raise exception 'metadata transport';end if;
 j:=h.content::jsonb;v:=j->1->0;
 if v->>'id' is distinct from p_code or v->'source'->>'id' is distinct from '2' or length(coalesce(v->>'sourceOrganization',''))<5 then raise exception 'metadata identity';end if;
 update fx_macro.series set source_organization=v->>'sourceOrganization',metadata_checked_at=now() where provider=m.provider and indicator=m.indicator;
end if;
url:='https://api.worldbank.org/v2/country/all/indicator/'||p_code||'?format=json&date='||p_start||':'||p_end||'&per_page=2000';
select * into h from fx_calendar_transport.http_get(url);body_bytes:=length(h.content);
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or body_bytes>1000000 then raise exception 'data transport %',h.status;end if;
j:=h.content::jsonb;
if jsonb_typeof(j->1)<>'array' or (j->0->>'pages')::int<>1 or j->0->>'sourceid'<>'2' or (j->0->>'total')::int<>jsonb_array_length(j->1) then raise exception 'incomplete response';end if;
raw:=jsonb_array_length(j->1);
if raw<100 or raw>2000 or exists(select 1 from jsonb_array_elements(j->1) x where x->'indicator'->>'id' is distinct from p_code or (x->>'date')!~'^[0-9]{4}$' or (x->>'date')::int not between p_start and p_end or (jsonb_typeof(x->'value') not in ('number','null'))) then raise exception 'invalid data response';end if;
last_update:=(j->0->>'lastupdated')::date;
if last_update is null or last_update>current_date then raise exception 'invalid source date';end if;
with incoming as (
 select e.area,make_date((x->>'date')::int,1,1) period,(x->>'value')::numeric value from jsonb_array_elements(j->1) x join fx_macro.economies e on e.iso3=x->>'countryiso3code' where jsonb_typeof(x->'value')='number'
), audit as (
 insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
 select m.provider,i.area,m.indicator,i.period,o.value,i.value,o.source_updated,last_update from incoming i join public.macro_observations o on o.provider=m.provider and o.area=i.area and o.indicator=m.indicator and o.period=i.period where o.value is distinct from i.value and (o.source_updated is null or o.source_updated<=last_update) returning 1
), upserted as (
 insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,source_updated)
 select m.provider,i.area,m.indicator,i.period,i.value,'annual',m.unit,m.series_code,last_update from incoming i
 on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,source_updated=excluded.source_updated,fetched_at=now()
 where (macro_observations.source_updated is null or macro_observations.source_updated<=excluded.source_updated) and (macro_observations.value,macro_observations.frequency,macro_observations.unit,macro_observations.source_updated) is distinct from (excluded.value,excluded.frequency,excluded.unit,excluded.source_updated) returning 1
) select (select count(*) from incoming),(select count(*) from upserted) into n,changed;
if n<1 then raise exception 'no observations';end if;
update fx_macro.jobs set state='success',attempts=0,last_success=now(),last_status='success',raw_rows=raw,stored_rows=n,source_updated=last_update,next_due=now()+case when p_end>=extract(year from now())-2 then interval '7 days' else interval '90 days' end where series_code=p_code and year_start=p_start and year_end=p_end;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(p_code,p_start,p_end,'success',raw,n,changed,body_bytes);
return jsonb_build_object('status','success','series',p_code,'start',p_start,'end',p_end,'raw',raw,'stored',n,'changed',changed,'bytes',body_bytes);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,15*(1<<least(attempts,6)))) where series_code=p_code and year_start=p_start and year_end=p_end;
insert into fx_macro.runs(series_code,year_start,year_end,status,bytes) values(p_code,p_start,p_end,'retry',body_bytes);
return jsonb_build_object('status','retry','series',p_code,'start',p_start,'end',p_end,'reason',failure);
end;end $fn$;
insert into fx_macro.jobs(series_code,year_start,year_end)
select series_code,y,least(y+5,extract(year from current_date)::int) from fx_macro.series cross join generate_series(1960,extract(year from current_date)::int,6) y where provider='World Bank' and enabled;
revoke all on all functions in schema fx_macro from public,anon,authenticated,service_role;
commit;