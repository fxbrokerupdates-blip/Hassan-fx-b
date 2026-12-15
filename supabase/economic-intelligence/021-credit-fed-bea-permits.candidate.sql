begin;
insert into fx_macro.providers(provider,rights_url,attribution) values
('Federal Reserve','https://www.federalreserve.gov/disclaimer.htm','Board of Governors of the Federal Reserve System, official public-domain statistical releases'),
('BEA','https://www.bea.gov/help/faq/147','U.S. Bureau of Economic Analysis, official release observations')
on conflict do nothing;
alter table public.macro_observations drop constraint macro_observations_provider_check;
alter table public.macro_observations add constraint macro_observations_provider_check check(provider in ('BIS','World Bank','ECB','BLS','US DOL','Eurostat','Federal Reserve','BEA')) not valid;
alter table public.macro_observations validate constraint macro_observations_provider_check;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('Federal Reserve','capacity_utilization','G17/CAPUTL/CAPUTL.B50001.S','monthly','percent','US total industrial capacity utilization, seasonally adjusted','https://www.federalreserve.gov/releases/g17/','Board of Governors of the Federal Reserve System, G.17',now(),true),
('Federal Reserve','central_bank_balance_sheet','H41/H41/RESPPMA_N.WW','weekly','millions of USD','US Federal Reserve total assets less eliminations from consolidation, Wednesday level','https://www.federalreserve.gov/releases/h41/','Board of Governors of the Federal Reserve System, H.4.1',now(),true),
('BIS','private_credit_growth','WS_TC/Q.P.A.M.XDC.A/yoy','quarterly','percent','Credit from all sectors to private non-financial sector, market value, domestic currency adjusted for breaks, year-on-year percent','https://data.bis.org/help/legal','Bank for International Settlements, WS_TC 2.0; no additional charge',now(),true),
('BIS','bank_lending_growth','WS_TC/Q.P.B.M.XDC.A/yoy','quarterly','percent','Credit from domestic banks to private non-financial sector, market value, domestic currency adjusted for breaks, year-on-year percent','https://data.bis.org/help/legal','Bank for International Settlements, WS_TC 2.0; no additional charge',now(),true),
('BEA','pce_yoy','BEA/pce-price-yoy/initial','monthly','percent','US PCE price index, year-on-year percent, originally reported releases (not latest revised NIPA series)','https://www.bea.gov/data/personal-consumption-expenditures-price-index','U.S. Bureau of Economic Analysis, Personal Income and Outlays',now(),true),
('BEA','core_pce_yoy','BEA/core-pce-price-yoy/initial','monthly','percent','US core PCE price index, year-on-year percent, originally reported releases (not latest revised NIPA series)','https://www.bea.gov/data/personal-consumption-expenditures-price-index-excluding-food-and-energy','U.S. Bureau of Economic Analysis, Personal Income and Outlays',now(),true),
('BEA','personal_income','BEA/personal-income-mom/initial','monthly','percent','US current-dollar personal income, month-on-month percent, originally reported releases','https://www.bea.gov/news/current-releases','U.S. Bureau of Economic Analysis, Personal Income and Outlays',now(),true),
('Eurostat','building_permits','sts_cobp_m/BPRM_DW/CPA_F41001_X_410014/SCA/I21','monthly','index 2021=100','Building permits number of dwellings index, residential buildings except residences for communities, calendar and seasonally adjusted, 2021=100','https://ec.europa.eu/eurostat/databrowser/view/sts_cobp_m/default/table?lang=en','Eurostat, sts_cobp_m',now(),true)
on conflict(provider,indicator) do nothing;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values
('permits','sts_cobp_m','monthly','freq=M&indic_bt=BPRM_DW&cpa2_1=CPA_F41001_X_410014&s_adj=SCA&unit=I21','{"freq":["M"],"indic_bt":["BPRM_DW"],"cpa2_1":["CPA_F41001_X_410014"],"s_adj":["SCA"],"unit":["I21"]}','["freq","indic_bt","cpa2_1","s_adj","unit","geo","time"]',array['building_permits']);
create table fx_macro.official_jobs(key text primary key check(key in ('fed-capacity','fed-assets','bis-credit','bea-release')),state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null default now(),attempts int not null default 0,last_success timestamptz,last_full timestamptz,last_status text,stored_rows int);
insert into fx_macro.official_jobs(key) values('fed-capacity'),('fed-assets'),('bis-credit'),('bea-release');
alter table fx_macro.official_jobs enable row level security;
revoke all on fx_macro.official_jobs from public,anon,authenticated,service_role;
create function fx_macro.import_official(p_key text) returns jsonb language plpgsql set search_path=pg_catalog as $fn$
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
 url:='https://www.federalreserve.gov/datadownload/Output.aspx?rel='||rel||'&series='||package||'&lastobs=&from='||to_char(cutoff,'MM%2FDD%2FYYYY')||'&to=&filetype=csv&label=include&layout=seriescolumn&type=package';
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
if rows_n<min_rows or latest is null or latest<current_date-max_age or latest>current_date or (p_key='bis-credit' and (countries<>9 or indicator_n<>2)) or (p_key='bea-release' and indicator_n<>3) then raise exception 'Official completeness or freshness';end if;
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
end;end $fn$;
create function fx_macro.run_official_due() returns jsonb language plpgsql set search_path=pg_catalog as $fn$
declare k text;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
select key into k from fx_macro.official_jobs where next_due<=now() order by next_due,key limit 1;
if not found then return '{"status":"not_due"}';end if;return fx_macro.import_official(k);end $fn$;
revoke all on function fx_macro.import_official(text),fx_macro.run_official_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-official-isolated','42 * * * *','select fx_macro.run_official_due();');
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
'official_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series','Official/'||key,'label',key,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',next_due,'attempts',attempts,'status',last_status) order by key),'[]') from fx_macro.official_jobs),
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
update fx_macro.eurostat_jobs set next_due=now() where 'Eurostat/'||group_key=p_code and state='retry' and next_due<=now();changed:=changed or found; update fx_macro.bls_extra_jobs set next_due=now() where 'BLS/extra/'||year_start=p_code and state='retry' and next_due<=now();changed:=changed or found; update fx_macro.bis_backfill_windows set next_due=now() where 'BIS/window/'||year_start=p_code and state='retry' and next_due<=now();changed:=changed or found; update fx_macro.official_jobs set next_due=now() where 'Official/'||key=p_code and state='retry' and next_due<=now();return changed or found;
end $function$;
commit;