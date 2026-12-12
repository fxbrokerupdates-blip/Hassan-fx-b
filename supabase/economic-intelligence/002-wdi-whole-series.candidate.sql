begin;
alter table fx_macro.jobs drop constraint jobs_check;
alter table fx_macro.jobs add constraint macro_jobs_window_check check(year_start>=1960 and year_end>=year_start and year_end-year_start<=100);
-- Old window jobs are kept as evidence; the complete-series job supersedes them.
alter table fx_macro.jobs add column superseded boolean not null default false;
update fx_macro.jobs set superseded=true;
insert into fx_macro.jobs(series_code,year_start,year_end) select series_code,1960,extract(year from current_date)::int from fx_macro.series where provider='World Bank' and enabled;
CREATE OR REPLACE FUNCTION fx_macro.import_wdi(p_code text, p_start integer, p_end integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare m fx_macro.series%rowtype;h record;j jsonb;v jsonb;url text;n int;changed int;raw int;last_update date;body_bytes int;failure text;
begin
if not pg_try_advisory_xact_lock(hashtextextended('macro-wdi:'||p_code ,0)) then return '{"status":"busy"}';end if;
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
url:='https://api.worldbank.org/v2/country/all/indicator/'||p_code||'?format=json&per_page=20000';
select * into h from fx_calendar_transport.http_get(url);body_bytes:=length(h.content);
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or body_bytes>6000000 then raise exception 'data transport %',h.status;end if;
j:=h.content::jsonb;
if jsonb_typeof(j->1)<>'array' or (j->0->>'pages')::int<>1 or j->0->>'sourceid'<>'2' or (j->0->>'total')::int<>jsonb_array_length(j->1) then raise exception 'incomplete response';end if;
raw:=jsonb_array_length(j->1);
if raw<100 or raw>20000 or exists(select 1 from jsonb_array_elements(j->1) x where x->'indicator'->>'id' is distinct from p_code or (x->>'date')!~'^[0-9]{4}$' or (x->>'date')::int not between 1960 and extract(year from current_date)::int or (jsonb_typeof(x->'value') not in ('number','null'))) then raise exception 'invalid data response';end if;
last_update:=(j->0->>'lastupdated')::date;
if last_update is null or last_update>current_date then raise exception 'invalid source date';end if;
with incoming as (
 select e.area,make_date((x->>'date')::int,1,1) period,(x->>'value')::numeric value from jsonb_array_elements(j->1) x join fx_macro.economies e on e.iso3=x->>'countryiso3code' where jsonb_typeof(x->'value')='number' and (x->>'date')::int between p_start and p_end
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
update fx_macro.jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where series_code=p_code and year_start=p_start and year_end=p_end;
insert into fx_macro.runs(series_code,year_start,year_end,status,bytes) values(p_code,p_start,p_end,'retry',body_bytes);
return jsonb_build_object('status','retry','series',p_code,'start',p_start,'end',p_end,'reason',failure);
end;end $function$
;
revoke all on function fx_macro.import_wdi(text,integer,integer) from public,anon,authenticated,service_role;
create function fx_macro.run_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j record;
begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
select series_code,year_start,year_end into j from fx_macro.jobs where not superseded and next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_wdi(j.series_code,j.year_start,j.year_end);
end $fn$;
revoke all on function fx_macro.run_due() from public,anon,authenticated,service_role;
commit;