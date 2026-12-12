begin;
-- Quarterly reference periods use their first day; allow up to 240 days from quarter end.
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
if not found or p_group not in ('production','retail_mom','retail_yoy','housing') then raise exception 'Unapproved Eurostat group';end if;
if j.next_due>now() then return '{"status":"not_due"}';end if;
cat_size:=cardinality(j.indicator_keys);
select string_agg('&geo='||geo,'' order by geo) into geo_filters from unnest(allowed_geo) geo;
full_archive:=j.last_full is null or j.last_full<now()-interval '90 days';
if j.frequency='monthly' then date_pattern:='^[0-9]{4}-(0[1-9]|1[0-2])$';max_age:=150;period_suffix:='-01';else date_pattern:='^[0-9]{4}-Q[1-4]$';max_age:=330;period_suffix:='-Q1';end if;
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
end;end $function$;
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
update fx_macro.eurostat_jobs set next_due=now() where 'Eurostat/'||group_key=p_code and state='retry' and next_due<=now();return changed or found;
end $function$;
revoke all on function fx_macro.import_eurostat(text) from public,anon,authenticated,service_role;
revoke all on function fx_macro.admin_retry(text) from public,anon;
update fx_macro.eurostat_jobs set next_due=now() where group_key='housing' and state='retry' and last_status='P0001:Eurostat archive completeness or freshness';
commit;