begin;
CREATE OR REPLACE FUNCTION fx_macro.import_eurostat(p_group text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare j fx_macro.eurostat_jobs%rowtype;h record;b jsonb;allowed_geo text[]:=array['EA21','AT','BE','BG','HR','CY','CZ','DK','EE','FI','FR','DE','EL','HU','IE','IT','LV','LT','LU','MT','NL','PL','PT','RO','SK','SI','ES','SE','IS','LI','NO','CH'];geo_filters text;start_code text;full_archive boolean;g_size int;t_size int;cat_size int;raw_n int;valid_n int;changed int;latest date;source_date date;failure text;observed_n int;min_rows int;max_age int;date_pattern text;period_suffix text;first_year int;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-eurostat:'||p_group,0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into j from fx_macro.eurostat_jobs where group_key=p_group;
if not found then raise exception 'Unapproved Eurostat group';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
cat_size:=cardinality(j.indicator_keys);
select string_agg('&geo='||geo,'' order by geo) into geo_filters from unnest(allowed_geo) geo;
full_archive:=j.last_full is null or j.last_full<now()-interval '90 days';
if j.frequency='annual' then date_pattern:='^[0-9]{4}$';max_age:=1100;period_suffix:='';elsif j.frequency='monthly' then date_pattern:='^[0-9]{4}-(0[1-9]|1[0-2])$';max_age:=150;period_suffix:='-01';else date_pattern:='^[0-9]{4}-Q[1-4]$';max_age:=330;period_suffix:='-Q1';end if;
first_year:=2000;if not full_archive then first_year:=extract(year from current_date)::int-3;end if;
start_code:=first_year::text||period_suffix;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_get('https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/'||j.dataset||'?lang=en&'||j.filters||geo_filters||'&sinceTimePeriod='||start_code);
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or h.content_type not ilike '%json%' or length(h.content)>2000000 then raise exception 'Eurostat transport %',h.status;end if;
b:=h.content::jsonb;
if b->'id' is distinct from j.dimension_order or jsonb_typeof(b->'value') is distinct from 'object' or b->>'class' is distinct from 'dataset' then raise exception 'Eurostat dataset identity';end if;
if exists(select 1 from jsonb_each(j.dimensions) d(key,val) where (select coalesce(jsonb_agg(k order by k),'[]') from jsonb_object_keys(b->'dimension'->d.key->'category'->'index') k) is distinct from (select coalesce(jsonb_agg(k order by k),'[]') from jsonb_array_elements_text(d.val) k)) then raise exception 'Eurostat dimensions mismatch';end if;
g_size:=(b->'size'->(jsonb_array_length(j.dimension_order)-2))::int;t_size:=(b->'size'->(jsonb_array_length(j.dimension_order)-1))::int;
if g_size is null or t_size is null or g_size<10 or g_size>cardinality(allowed_geo) or t_size<4 or t_size>400 then raise exception 'Eurostat dimension size';end if;
if exists(select 1 from jsonb_each_text(b->'dimension'->'geo'->'category'->'index') x where not x.key=any(allowed_geo) or x.value::int not between 0 and g_size-1) or (select count(distinct value) from jsonb_each_text(b->'dimension'->'geo'->'category'->'index'))<>g_size then raise exception 'Eurostat geographic rights or index';end if;
if exists(select 1 from jsonb_each_text(b->'dimension'->'time'->'category'->'index') x where x.value::int not between 0 and t_size-1 or not coalesce(x.key~date_pattern,false)) or (select count(distinct value) from jsonb_each_text(b->'dimension'->'time'->'category'->'index'))<>t_size then raise exception 'Eurostat time index';end if;
select count(*) into raw_n from jsonb_each(b->'value');
if raw_n<100 or raw_n>cat_size*g_size*t_size or exists(select 1 from jsonb_each(b->'value') x where x.key!~'^[0-9]+$' or x.key::int>=cat_size*g_size*t_size or jsonb_typeof(x.value) not in ('number','null')) then raise exception 'Eurostat values shape';end if;
source_date:=(b->>'updated')::timestamptz::date;
if source_date is null or source_date>current_date then raise exception 'Eurostat source update';end if;
with decoded as materialized(
select case when p_group='production' then case when (v.key::int/(g_size*t_size))=(b->'dimension'->'nace_r2'->'category'->'index'->>'B-D')::int then 'industrial_production' else 'manufacturing_production' end when p_group='fiscal' then case (v.key::int/(g_size*t_size)) when (b->'dimension'->'na_item'->'category'->'index'->>'TR')::int then 'government_revenue' when (b->'dimension'->'na_item'->'category'->'index'->>'TE')::int then 'government_expenditure' else 'budget_balance' end when p_group='trade' then case (v.key::int/(g_size*t_size)) when (b->'dimension'->'stk_flow'->'category'->'index'->>'CRE')::int then 'exports' when (b->'dimension'->'stk_flow'->'category'->'index'->>'DEB')::int then 'imports' else 'trade_balance' end else j.indicator_keys[1] end indicator,
case g.key when 'EA21' then 'XM' when 'EL' then 'GR' else g.key end area,
case when j.frequency='annual' then make_date(t.key::int,1,1) when j.frequency='monthly' then (t.key||'-01')::date else make_date(left(t.key,4)::int,(right(t.key,1)::int-1)*3+1,1) end period,
(v.value#>>'{}')::numeric value
from jsonb_each(b->'value') v join jsonb_each_text(b->'dimension'->'geo'->'category'->'index') g on g.value::int=(v.key::int/t_size)%g_size join jsonb_each_text(b->'dimension'->'time'->'category'->'index') t on t.value::int=v.key::int%t_size where jsonb_typeof(v.value)='number'
),incoming as materialized(
select d.*,m.series_code,m.unit from decoded d join fx_macro.economies e using(area) join fx_macro.series m on m.provider='Eurostat' and m.indicator=d.indicator and m.frequency=j.frequency and m.enabled and m.metadata_checked_at is not null where d.period>=date '2000-01-01' and d.period<=current_date and abs(d.value)<=1000000
),audit as(
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
select 'Eurostat',i.area,i.indicator,i.period,o.value,i.value,o.source_updated,source_date from incoming i join public.macro_observations o on o.provider='Eurostat' and o.area=i.area and o.indicator=i.indicator and o.period=i.period where o.value is distinct from i.value and (o.source_updated is null or o.source_updated<=source_date) returning 1
),upserted as(
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,source_updated) select 'Eurostat',area,indicator,period,value,j.frequency,unit,series_code,source_date from incoming
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,source_updated=excluded.source_updated,fetched_at=now() where (macro_observations.source_updated is null or macro_observations.source_updated<=excluded.source_updated) and (macro_observations.value,macro_observations.unit,macro_observations.source_updated,macro_observations.source_series) is distinct from (excluded.value,excluded.unit,excluded.source_updated,excluded.source_series) returning 1
) select (select count(*) from incoming),(select count(*) from upserted),(select max(period) from incoming),(select count(distinct indicator) from incoming) into valid_n,changed,latest,observed_n;
min_rows:=100*cat_size;if j.frequency='annual' then min_rows:=40*cat_size;elsif full_archive then min_rows:=500*cat_size;end if;
if valid_n<min_rows or observed_n<>cat_size or latest is null or latest<current_date-max_age then raise exception 'Eurostat archive completeness or freshness';end if;
update fx_macro.series set source_organization='Eurostat, '||j.dataset||' (accessed '||current_date||')' where provider='Eurostat' and indicator=any(j.indicator_keys);
update fx_macro.eurostat_jobs set state='success',attempts=0,last_success=now(),last_full=case when full_archive then now() else last_full end,last_status='success',stored_rows=(select count(*) from public.macro_observations where provider='Eurostat' and indicator=any(j.indicator_keys)),next_due=now()+interval '1 day' where group_key=p_group;
insert into fx_macro.runs(series_code,status,raw_rows,stored_rows,changed_rows,bytes) values('Eurostat/'||p_group,'success',raw_n,valid_n,changed,length(h.content));
return jsonb_build_object('status','success','group',p_group,'stored',valid_n,'changed',changed,'latest',latest);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.eurostat_jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where group_key=p_group;
insert into fx_macro.runs(series_code,status) values('Eurostat/'||p_group,'retry');
return jsonb_build_object('status','retry','group',p_group,'reason',failure);
end;end $function$
;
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
end;end $function$
;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values('trade','ei_bpm6ca_q','quarterly','freq=Q&unit=MIO_EUR&s_adj=NSA&sector10=S1&sectpart=S1&partner=WRL_REST&stk_flow=BAL&stk_flow=CRE&stk_flow=DEB&bop_item=GS','{"freq":["Q"],"unit":["MIO_EUR"],"s_adj":["NSA"],"sector10":["S1"],"sectpart":["S1"],"partner":["WRL_REST"],"stk_flow":["BAL","CRE","DEB"],"bop_item":["GS"]}','["freq","unit","s_adj","sector10","sectpart","partner","stk_flow","bop_item","geo","time"]',array['exports','imports','trade_balance']) on conflict(group_key) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','exports','ei_bpm6ca_q/GS/CRE','quarterly','million EUR','Goods and services exports (BPM6 credits), rest of world, not seasonally adjusted','https://ec.europa.eu/eurostat/databrowser/view/ei_bpm6ca_q/default/table?lang=en','Eurostat, ei_bpm6ca_q',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','imports','ei_bpm6ca_q/GS/DEB','quarterly','million EUR','Goods and services imports (BPM6 debits), rest of world, not seasonally adjusted','https://ec.europa.eu/eurostat/databrowser/view/ei_bpm6ca_q/default/table?lang=en','Eurostat, ei_bpm6ca_q',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','trade_balance','ei_bpm6ca_q/GS/BAL','quarterly','million EUR','Goods and services balance (BPM6), rest of world, not seasonally adjusted','https://ec.europa.eu/eurostat/databrowser/view/ei_bpm6ca_q/default/table?lang=en','Eurostat, ei_bpm6ca_q',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values('current_account','ei_bpm6ca_q','quarterly','freq=Q&unit=MIO_EUR&s_adj=NSA&sector10=S1&sectpart=S1&partner=WRL_REST&stk_flow=BAL&bop_item=CA','{"freq":["Q"],"unit":["MIO_EUR"],"s_adj":["NSA"],"sector10":["S1"],"sectpart":["S1"],"partner":["WRL_REST"],"stk_flow":["BAL"],"bop_item":["CA"]}','["freq","unit","s_adj","sector10","sectpart","partner","stk_flow","bop_item","geo","time"]',array['current_account']) on conflict(group_key) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','current_account','ei_bpm6ca_q/CA/BAL','quarterly','million EUR','Current account balance (BPM6), rest of world, not seasonally adjusted','https://ec.europa.eu/eurostat/databrowser/view/ei_bpm6ca_q/default/table?lang=en','Eurostat, ei_bpm6ca_q',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values('fdi','tipsbp90','annual','freq=A&unit=PC_GDP&s_adj=NSA&bop_item=FA__D__F&stk_flow=LIAB&partner=WRL_REST','{"freq":["A"],"unit":["PC_GDP"],"s_adj":["NSA"],"bop_item":["FA__D__F"],"stk_flow":["LIAB"],"partner":["WRL_REST"]}','["freq","unit","s_adj","bop_item","stk_flow","partner","geo","time"]',array['fdi']) on conflict(group_key) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','fdi','tipsbp90/FA__D__F/LIAB','annual','percent of GDP','Direct investment liabilities flows, rest of world, percent of GDP','https://ec.europa.eu/eurostat/databrowser/view/tipsbp90/default/table?lang=en','Eurostat, tipsbp90',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values('business_confidence','ei_bssi_m_r2','monthly','freq=M&indic=BS-ICI-BAL&s_adj=SA','{"freq":["M"],"indic":["BS-ICI-BAL"],"s_adj":["SA"]}','["freq","indic","s_adj","geo","time"]',array['business_confidence']) on conflict(group_key) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','business_confidence','ei_bssi_m_r2/BS-ICI-BAL/SA','monthly','balance percentage points','Industrial business confidence survey balance, seasonally adjusted (industry sector)','https://ec.europa.eu/eurostat/databrowser/view/ei_bssi_m_r2/default/table?lang=en','Eurostat, ei_bssi_m_r2',now(),true) on conflict(provider,indicator) do nothing;
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values('consumer_confidence','ei_bsco_m','monthly','freq=M&indic=BS-CSMCI&s_adj=SA&unit=BAL','{"freq":["M"],"indic":["BS-CSMCI"],"s_adj":["SA"],"unit":["BAL"]}','["freq","indic","s_adj","unit","geo","time"]',array['consumer_confidence']) on conflict(group_key) do nothing;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values('Eurostat','consumer_confidence','ei_bsco_m/BS-CSMCI/SA','monthly','balance percentage points','Consumer confidence survey balance, seasonally adjusted','https://ec.europa.eu/eurostat/databrowser/view/ei_bsco_m/default/table?lang=en','Eurostat, ei_bsco_m',now(),true) on conflict(provider,indicator) do nothing;
update fx_macro.official_jobs set next_due=now() where key in ('fed-capacity','fed-assets') and last_status='P0001:Fed CSV transport 200';
commit;