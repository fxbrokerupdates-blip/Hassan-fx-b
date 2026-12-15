begin;
insert into fx_macro.providers values ('ABS','https://www.abs.gov.au/website-privacy-copyright-and-disclaimer','Source: Australian Bureau of Statistics, CC BY 4.0') on conflict do nothing;
alter table public.macro_observations drop constraint macro_observations_provider_check;
alter table public.macro_observations add constraint macro_observations_provider_check check(provider in ('BIS','World Bank','ECB','BLS','US DOL','Eurostat','Federal Reserve','BEA','Bank of Canada','ABS'));
alter table fx_macro.official_jobs drop constraint official_jobs_key_check;
alter table fx_macro.official_jobs add constraint official_jobs_key_check check(key in ('fed-capacity','fed-assets','bis-credit','bea-release','ecb-expectations','boc-fx-reserves','abs-housing-starts'));
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values ('ABS','housing_starts','BUILDING_ACTIVITY/M6.AUS.CUR.1.9.100.20.Q','quarterly','dwellings','Australia total new residential dwelling units commenced, public and private sectors, seasonally adjusted, quarterly count','https://www.abs.gov.au/website-privacy-copyright-and-disclaimer','Source: Australian Bureau of Statistics, Building Activity, Australia (CC BY 4.0)',now(),true) on conflict do nothing;
insert into fx_macro.official_jobs(key) values('abs-housing-starts') on conflict do nothing;
CREATE OR REPLACE FUNCTION fx_macro.import_official(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare j fx_macro.official_jobs%rowtype;h record;m fx_macro.series%rowtype;body_bytes int;lines text[];pos int;url text;rel text;package text;series_id text;period_pattern text;expected_unit text;expected_mult text;expected_ccy text;cutoff date;start_code text;full_archive boolean;input_rows jsonb;rows_n int;changed int;latest date;earliest date;countries int;indicator_n int;min_rows int;max_age int;failure text;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-official:'||p_key,0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into j from fx_macro.official_jobs where key=p_key;
if not found then raise exception 'Unapproved official job';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
full_archive:=j.last_full is null or j.last_full<now()-interval '90 days';
cutoff:=date '2000-01-01';if not full_archive then cutoff:=date_trunc('year',current_date-interval '3 years')::date;end if;
begin
if p_key in ('fed-capacity','fed-assets') then
 if p_key='fed-capacity' then
  rel:='G17';package:='f213ee970e317c0f3cc80e775d35b8e5';series_id:='CAPUTL.B50001.S';period_pattern:='^[0-9]{4}-(0[1-9]|1[0-2])$';expected_unit:='"Percentage"';expected_mult:='"1"';expected_ccy:='"NA"';min_rows:=24;max_age:=100;
  select * into m from fx_macro.series where provider='Federal Reserve' and indicator='capacity_utilization';
 else
  rel:='H41';package:='ccfdc0c8cb86be87af324da79a6f8826';series_id:='RESPPMA_N.WW';period_pattern:='^[0-9]{4}-[0-9]{2}-[0-9]{2}$';expected_unit:='"Currency"';expected_mult:='"1000000"';expected_ccy:='"USD"';min_rows:=100;max_age:=21;
  select * into m from fx_macro.series where provider='Federal Reserve' and indicator='central_bank_balance_sheet';
 end if;
 if not m.enabled or m.metadata_checked_at is null then raise exception 'Unapproved Fed mapping';end if;
 url:='https://www.federalreserve.gov/datadownload/Output.aspx?rel='||rel||'&series='||package||'&lastobs=&from=&to=&filetype=csv&label=include&layout=seriescolumn&type=package';
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into h from fx_calendar_transport.http_get(url);perform fx_calendar_transport.http_reset_curlopt();body_bytes:=length(h.content);
 if h.status<>200 or h.content_type not ilike '%csv%' or body_bytes>2000000 then raise exception 'Fed CSV transport %',h.status;end if;
 lines:=string_to_array(trim(trailing E'\n' from replace(h.content,E'\r','')),E'\n');
 pos:=array_position(string_to_array(lines[6],','),'"'||series_id||'"');
 if pos is null or split_part(lines[6],',',1)<>'"Time Period"' or trim(both ' ' from split_part(lines[5],',',pos))<>'"'||m.series_code||'"' or split_part(lines[2],',',pos)<>expected_unit or split_part(lines[3],',',pos)<>expected_mult or split_part(lines[4],',',pos)<>expected_ccy then raise exception 'Fed CSV identity or unit';end if;
 if exists(select 1 from unnest(lines[7:]) l where not coalesce(split_part(l,',',1)~period_pattern,false) or split_part(l,',',pos)!~'^([0-9]+([.][0-9]+)?)?$') then raise exception 'Fed CSV invalid row';end if;
 select jsonb_agg(jsonb_build_object('provider',m.provider,'area','US','indicator',m.indicator,'period',period,'value',value,'frequency',m.frequency,'unit',m.unit,'source_series',m.series_code))
 into input_rows from (select case when m.frequency='monthly' then (split_part(l,',',1)||'-01')::date else split_part(l,',',1)::date end period,split_part(l,',',pos)::numeric value from unnest(lines[7:])l where split_part(l,',',pos)<>'') x where period between cutoff and current_date and value>0 and value<1000000000 and (m.frequency<>'weekly' or extract(dow from period)=3);
elsif p_key='bis-credit' then
 min_rows:=150;max_age:=330;
 start_code:=to_char(cutoff-interval '1 year','YYYY')||'-Q1';
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into h from fx_calendar_transport.http_get('https://stats.bis.org/api/v1/data/WS_TC/Q.US+XM+GB+JP+AU+NZ+CA+CH+CN.P.A+B.M.XDC.A?startPeriod='||start_code||'&format=csv');perform fx_calendar_transport.http_reset_curlopt();body_bytes:=length(h.content);
 if h.status<>200 or body_bytes>2000000 or trim(trailing E'\r' from split_part(h.content,E'\n',1))<>'FREQ,BORROWERS_CTY,TC_BORROWERS,TC_LENDERS,VALUATION,UNIT_TYPE,TC_ADJUST,COLLECTION,DECIMALS,UNIT_MULT,UNIT_MEASURE,TITLE_TS,TIME_PERIOD,OBS_VALUE,OBS_STATUS,OBS_PRE_BREAK,OBS_CONF' then raise exception 'BIS credit transport or header %',h.status;end if;
 with raw as materialized(
 select split_part(l,',',2) area,split_part(l,',',4) lender,make_date(left(a[1],4)::int,(right(a[1],1)::int-1)*3+1,1) period,a[2]::numeric*power(10::numeric,split_part(l,',',10)::int) value
 from string_to_table(replace(h.content,E'\r',''),E'\n')l cross join lateral regexp_match(l,',([0-9]{4}-Q[1-4]),([0-9]+(?:\.[0-9]+)?),[A-Z],[^,]*,F$')a
 where split_part(l,',',1)='Q' and split_part(l,',',2) in ('US','XM','GB','JP','AU','NZ','CA','CH','CN') and split_part(l,',',3)='P' and split_part(l,',',4) in ('A','B') and split_part(l,',',5)='M' and split_part(l,',',6)='XDC' and split_part(l,',',7)='A' and split_part(l,',',10)~'^[0-9]{1,2}$'
 ), calculated as (
 select a.area,a.period,case a.lender when 'A' then 'private_credit_growth' else 'bank_lending_growth' end indicator,round(100*(a.value/z.value-1),6) value from raw a join raw z on z.area=a.area and z.lender=a.lender and z.period=(a.period-interval '1 year')::date where a.period between cutoff and current_date and a.value>0 and z.value>0
 )
 select jsonb_agg(jsonb_build_object('provider','BIS','area',c.area,'indicator',c.indicator,'period',c.period,'value',c.value,'frequency','quarterly','unit','percent','source_series',s.series_code))
 into input_rows from calculated c join fx_macro.series s on s.provider='BIS' and s.indicator=c.indicator and s.enabled and s.metadata_checked_at is not null;
elsif p_key='ecb-expectations' then
 min_rows:=100;max_age:=120;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into h from fx_calendar_transport.http_get('https://data-api.ecb.europa.eu/service/data/CES/M.DE+IT+ES+FR+NL+BE+FI+AT+GR+PT+IE.ALL.T.C1120.NUM_VAR.WM?format=csvdata&detail=dataonly&startPeriod='||to_char(greatest(cutoff,date '2020-01-01'),'YYYY-MM'));
 perform fx_calendar_transport.http_reset_curlopt();body_bytes:=length(h.content);
 if h.status<>200 or h.content_type not ilike '%csv%' or body_bytes>500000 or trim(trailing E'\r' from split_part(h.content,E'\n',1))<>'KEY,FREQ,REF_AREA,CES_BREAKDOWN,CES_CUSTOM,CES_VARIABLE,CES_ANSWER,CES_DENOM,TIME_PERIOD,OBS_VALUE' then raise exception 'ECB CES identity or transport';end if;
 with raw as(select regexp_match(l,'^CES\.M\.(AT|BE|DE|ES|FI|FR|GR|IE|IT|NL|PT)\.ALL\.T\.C1120\.NUM_VAR\.WM,M,\1,ALL,T,C1120,NUM_VAR,WM,([0-9]{4}-(?:0[1-9]|1[0-2])),(-?[0-9]+(?:\.[0-9]+)?)$') a from string_to_table(replace(h.content,E'\r',''),E'\n') l),
 rows as(select a[1] area,(a[2]||'-01')::date period,a[3]::numeric value from raw where a is not null)
 select jsonb_agg(jsonb_build_object('provider','ECB','area',area,'indicator','inflation_expectations','period',period,'value',value,'frequency','monthly','unit','percent','source_series','CES/M/{area}/ALL/T/C1120/NUM_VAR/WM')) into input_rows from rows where period between cutoff and current_date and abs(value)<=100;
elsif p_key='boc-fx-reserves' then
 min_rows:=30;max_age:=60;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into h from fx_calendar_transport.http_get('https://www.bankofcanada.ca/valet/observations/V15943317,V15943318/json?start_date='||cutoff);
 perform fx_calendar_transport.http_reset_curlopt();body_bytes:=length(h.content);
 if h.status<>200 or h.content_type not ilike '%json%' or body_bytes>1000000 then raise exception 'BoC reserves transport';end if;
 if h.content::jsonb->'seriesDetail'->'V15943317'->>'label'<>'U.S. dollars' or h.content::jsonb->'seriesDetail'->'V15943318'->>'label'<>'Other Foreign Currencies' then raise exception 'BoC reserves metadata';end if;
 with raw as(select (o->>'d')::date period,(o->'V15943317'->>'v')::numeric usd,(o->'V15943318'->>'v')::numeric other from jsonb_array_elements(h.content::jsonb->'observations') o where o->>'d'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and o->'V15943317'->>'v'~'^[0-9]+(\.[0-9]+)?$' and o->'V15943318'->>'v'~'^[0-9]+(\.[0-9]+)?$')
 select jsonb_agg(jsonb_build_object('provider','Bank of Canada','area','CA','indicator','fx_reserves','period',period,'value',usd+other,'frequency','weekly','unit','million USD','source_series','V15943317+V15943318')) into input_rows from raw where period between cutoff and current_date;
elsif p_key='abs-housing-starts' then
 min_rows:=10;max_age:=330;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into h from fx_calendar_transport.http_get('https://data.api.abs.gov.au/rest/data/ABS,BUILDING_ACTIVITY,1.0.0/M6.AUS.CUR.1.9.100.20.Q?startPeriod='||to_char(cutoff,'YYYY')||'-Q1&format=csvfile');
 perform fx_calendar_transport.http_reset_curlopt();body_bytes:=length(h.content);
 if h.status<>200 or body_bytes>100000 or trim(trailing E'\r' from split_part(h.content,E'\n',1))<>'DATAFLOW,MEASURE,REGION,PRICE_ADJ,BLD_WORK_TYPE,SECTOR_OWN,TYPE_BLDG,TSEST,FREQ,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,UNIT_MULT,OBS_STATUS,OBS_COMMENT' then raise exception 'ABS housing CSV identity or transport';end if;
 with raw as(select regexp_match(l,'^ABS:BUILDING_ACTIVITY\(1\.0\.0\),M6,AUS,CUR,1,9,100,20,Q,([0-9]{4})-Q([1-4]),([0-9]+),NUM,0,([^,]*),.*$') a from string_to_table(replace(h.content,E'\r',''),E'\n') l),
 rows as(select make_date(a[1]::int,(a[2]::int-1)*3+1,1) period,a[3]::numeric value from raw where a is not null and coalesce(a[4],'') not in ('m','M'))
 select jsonb_agg(jsonb_build_object('provider','ABS','area','AU','indicator','housing_starts','period',period,'value',value,'frequency','quarterly','unit','dwellings','source_series','BUILDING_ACTIVITY/M6.AUS.CUR.1.9.100.20.Q')) into input_rows from rows where period between cutoff and current_date and value between 0 and 1000000;
elsif p_key='bea-release' then
 min_rows:=3;max_age:=150;
 -- Read-only reuse of previously authorized original release observations; never touch calendar records.
 with mapped as(
 select case series_key when 'pce-price-yoy' then 'pce_yoy' when 'core-pce-price-yoy' then 'core_pce_yoy' else 'personal_income' end indicator,(reference_period||'-01')::date period,replace(value_text,'%','')::numeric value,released_at,observed_at
 from fx_calendar_history.release_observation
 where provider='BEA' and currency='USD' and source_policy='official_storage_authorized' and value_kind='actual' and series_key in ('pce-price-yoy','core-pce-price-yoy','personal-income-mom') and reference_period~'^[0-9]{4}-(0[1-9]|1[0-2])$' and value_text~'^-?[0-9]+([.][0-9]+)?%$' and released_at<=now() and source_url~'^https://www\.bea\.gov/news/[0-9]{4}/personal-income-and-outlays-[a-z]+-[0-9]{4}/?$'
 ), selected as(
 select distinct on(indicator,period) * from mapped order by indicator,period,released_at asc,observed_at desc
 )
 select jsonb_agg(jsonb_build_object('provider','BEA','area','US','indicator',a.indicator,'period',a.period,'value',a.value,'frequency','monthly','unit','percent','source_series',s.series_code,'published_at',a.released_at))
 into input_rows from selected a join fx_macro.series s on s.provider='BEA' and s.indicator=a.indicator and s.enabled and s.metadata_checked_at is not null;
else raise exception 'Unapproved official source';end if;
if input_rows is null then raise exception 'Official no observations';end if;
select count(*),min(period),max(period),count(distinct area),count(distinct indicator) into rows_n,earliest,latest,countries,indicator_n from jsonb_to_recordset(input_rows)x(provider text,area text,indicator text,period date,value numeric);
if rows_n<min_rows or latest is null or latest<current_date-max_age or latest>current_date or (p_key='bis-credit' and (countries<>9 or indicator_n<>2)) or (p_key='bea-release' and indicator_n<>3) or (p_key='ecb-expectations' and countries<>11) then raise exception 'Official completeness or freshness';end if;
if exists(select 1 from jsonb_to_recordset(input_rows)x(provider text,area text,indicator text,period date,value numeric) group by provider,area,indicator,period having count(*)>1) then raise exception 'Official duplicate key';end if;
with incoming as materialized(select * from jsonb_to_recordset(input_rows)x(provider text,area text,indicator text,period date,value numeric,frequency text,unit text,source_series text,published_at timestamptz)),audit as(
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
select i.provider,i.area,i.indicator,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o using(provider,area,indicator,period) where o.value is distinct from i.value returning 1
),upserted as(
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,published_at) select provider,area,indicator,period,value,frequency,unit,source_series,published_at from incoming
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,published_at=excluded.published_at,fetched_at=now() where (macro_observations.value,macro_observations.unit,macro_observations.frequency,macro_observations.published_at,macro_observations.source_series) is distinct from (excluded.value,excluded.unit,excluded.frequency,excluded.published_at,excluded.source_series) returning 1
) select count(*) into changed from upserted;
update fx_macro.official_jobs set state='success',attempts=0,last_success=now(),last_full=case when full_archive then now() else last_full end,last_status='success',stored_rows=rows_n,next_due=now()+interval '1 day' where key=p_key;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values('Official/'||p_key,extract(year from earliest)::int,extract(year from latest)::int,'success',rows_n,rows_n,changed,body_bytes);
return jsonb_build_object('status','success','group',p_key,'stored',rows_n,'changed',changed,'earliest',earliest,'latest',latest,'economies',countries);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.official_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where key=p_key;
insert into fx_macro.runs(series_code,status,bytes) values('Official/'||p_key,'retry',body_bytes);
return jsonb_build_object('status','retry','group',p_key,'reason',failure);
end;end $function$
;
commit;