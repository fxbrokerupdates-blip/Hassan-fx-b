begin;
insert into fx_macro.providers(provider,rights_url,attribution) values('Eurostat','https://ec.europa.eu/eurostat/help/copyright-notice','European Commission, Eurostat; commercial reuse of EU/EFTA statistics with source attribution') on conflict do nothing;
alter table public.macro_observations drop constraint macro_observations_provider_check;
alter table public.macro_observations add constraint macro_observations_provider_check check(provider in ('BIS','World Bank','ECB','BLS','US DOL','Eurostat')) not valid;
alter table public.macro_observations validate constraint macro_observations_provider_check;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('Eurostat','industrial_production','sts_inpr_m/B-D/SCA/I21','monthly','index 2021=100','Industrial production volume (B-D), calendar and seasonally adjusted, index 2021=100; euro area EA21 fixed composition','https://ec.europa.eu/eurostat/databrowser/view/sts_inpr_m/default/table?lang=en','Eurostat, sts_inpr_m',now(),true),
('Eurostat','manufacturing_production','sts_inpr_m/C/SCA/I21','monthly','index 2021=100','Manufacturing production volume (C), calendar and seasonally adjusted, index 2021=100; euro area EA21 fixed composition','https://ec.europa.eu/eurostat/databrowser/view/sts_inpr_m/default/table?lang=en','Eurostat, sts_inpr_m',now(),true),
('Eurostat','retail_sales_mom','sts_trtu_m/G47/SCA/PCH_PRE','monthly','percent','Retail trade volume excluding motor vehicles, seasonally and calendar adjusted, month-on-month percent; euro area EA21 fixed composition','https://ec.europa.eu/eurostat/databrowser/view/sts_trtu_m/default/table?lang=en','Eurostat, sts_trtu_m',now(),true),
('Eurostat','retail_sales_yoy','sts_trtu_m/G47/CA/PCH_SM','monthly','percent','Retail trade volume excluding motor vehicles, calendar adjusted, year-on-year percent; euro area EA21 fixed composition','https://ec.europa.eu/eurostat/databrowser/view/sts_trtu_m/default/table?lang=en','Eurostat, sts_trtu_m',now(),true),
('Eurostat','house_price_index','prc_hpi_q/TOTAL/I15_Q','quarterly','index 2015=100','House price index, total dwellings, quarterly index 2015=100; euro area EA21 fixed composition','https://ec.europa.eu/eurostat/databrowser/view/prc_hpi_q/default/table?lang=en','Eurostat, prc_hpi_q',now(),true)
on conflict(provider,indicator) do nothing;
create table fx_macro.eurostat_jobs(group_key text primary key,dataset text not null,frequency text not null,filters text not null,dimensions jsonb not null,dimension_order jsonb not null,indicator_keys text[] not null,state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null default now(),attempts int not null default 0,last_success timestamptz,last_full timestamptz,last_status text,stored_rows int);
insert into fx_macro.eurostat_jobs(group_key,dataset,frequency,filters,dimensions,dimension_order,indicator_keys) values
('production','sts_inpr_m','monthly','freq=M&indic_bt=PRD&nace_r2=B-D&nace_r2=C&s_adj=SCA&unit=I21','{"freq":["M"],"indic_bt":["PRD"],"nace_r2":["B-D","C"],"s_adj":["SCA"],"unit":["I21"]}','["freq","indic_bt","nace_r2","s_adj","unit","geo","time"]',array['industrial_production','manufacturing_production']),
('retail_mom','sts_trtu_m','monthly','freq=M&indic_bt=VOL_SLS&nace_r2=G47&s_adj=SCA&unit=PCH_PRE','{"freq":["M"],"indic_bt":["VOL_SLS"],"nace_r2":["G47"],"s_adj":["SCA"],"unit":["PCH_PRE"]}','["freq","indic_bt","nace_r2","s_adj","unit","geo","time"]',array['retail_sales_mom']),
('retail_yoy','sts_trtu_m','monthly','freq=M&indic_bt=VOL_SLS&nace_r2=G47&s_adj=CA&unit=PCH_SM','{"freq":["M"],"indic_bt":["VOL_SLS"],"nace_r2":["G47"],"s_adj":["CA"],"unit":["PCH_SM"]}','["freq","indic_bt","nace_r2","s_adj","unit","geo","time"]',array['retail_sales_yoy']),
('housing','prc_hpi_q','quarterly','freq=Q&purchase=TOTAL&unit=I15_Q','{"freq":["Q"],"purchase":["TOTAL"],"unit":["I15_Q"]}','["freq","purchase","unit","geo","time"]',array['house_price_index']);
alter table fx_macro.eurostat_jobs enable row level security;
revoke all on fx_macro.eurostat_jobs from public,anon,authenticated,service_role;
create function fx_macro.import_eurostat(p_group text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_macro.eurostat_jobs%rowtype;h record;b jsonb;allowed_geo text[]:=array['EA21','AT','BE','BG','HR','CY','CZ','DK','EE','FI','FR','DE','EL','HU','IE','IT','LV','LT','LU','MT','NL','PL','PT','RO','SK','SI','ES','SE','IS','LI','NO','CH'];geo_filters text;start_code text;full_archive boolean;g_size int;t_size int;cat_size int;raw_n int;valid_n int;changed int;latest date;source_date date;failure text;observed_n int;min_rows int;max_age int;date_pattern text;period_suffix text;first_year int;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-eurostat:'||p_group,0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into j from fx_macro.eurostat_jobs where group_key=p_group;
if not found or p_group not in ('production','retail_mom','retail_yoy','housing') then raise exception 'Unapproved Eurostat group';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
cat_size:=cardinality(j.indicator_keys);
select string_agg('&geo='||geo,'' order by geo) into geo_filters from unnest(allowed_geo) geo;
full_archive:=j.last_full is null or j.last_full<now()-interval '90 days';
if j.frequency='monthly' then date_pattern:='^[0-9]{4}-(0[1-9]|1[0-2])$';max_age:=150;period_suffix:='-01';else date_pattern:='^[0-9]{4}-Q[1-4]$';max_age:=240;period_suffix:='-Q1';end if;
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
select case when p_group='production' then case when (v.key::int/(g_size*t_size))=(b->'dimension'->'nace_r2'->'category'->'index'->>'B-D')::int then 'industrial_production' else 'manufacturing_production' end else j.indicator_keys[1] end indicator,
case g.key when 'EA21' then 'XM' when 'EL' then 'GR' else g.key end area,
case when j.frequency='monthly' then (t.key||'-01')::date else make_date(left(t.key,4)::int,(right(t.key,1)::int-1)*3+1,1) end period,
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
min_rows:=100*cat_size;if full_archive then min_rows:=500*cat_size;end if;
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
end;end $fn$;
create function fx_macro.run_eurostat_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare k text;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
select group_key into k from fx_macro.eurostat_jobs where next_due<=now() order by next_due,group_key limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_eurostat(k);end $fn$;
revoke all on function fx_macro.import_eurostat(text),fx_macro.run_eurostat_due() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-eurostat-isolated','51 * * * *','select fx_macro.run_eurostat_due();');
commit;