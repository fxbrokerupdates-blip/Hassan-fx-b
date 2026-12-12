begin;
-- Recover only the failed whole-series jobs; successful existing jobs are left untouched.
create table fx_macro.wdi_recovery_windows(series_code text not null,year_start int not null,year_end int not null check(year_end>=year_start and year_end-year_start<10),state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null,attempts int not null default 0,last_success timestamptz,last_status text,raw_rows int,stored_rows int,primary key(series_code,year_start));
alter table fx_macro.wdi_recovery_windows enable row level security;
revoke all on fx_macro.wdi_recovery_windows from public,anon,authenticated,service_role;
insert into fx_macro.wdi_recovery_windows(series_code,year_start,year_end,next_due)
select j.series_code,y,least(y+9,j.year_end),j.next_due from fx_macro.jobs j cross join lateral generate_series(j.year_start,j.year_end,10)y where not j.superseded and j.state='retry' on conflict do nothing;
create function fx_macro.import_wdi_recovery(p_code text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare m fx_macro.series%rowtype;w fx_macro.wdi_recovery_windows%rowtype;h record;b jsonb;v jsonb;raw_n int;n int;changed int;last_update date;body_bytes int;failure text;complete boolean;next_time timestamptz;
begin
if not pg_try_advisory_xact_lock(hashtextextended('macro-wdi:'||p_code,0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into m from fx_macro.series where provider='World Bank' and series_code=p_code and enabled;
if not found or not exists(select 1 from fx_macro.jobs where series_code=p_code and not superseded and next_due<=now()) then return '{"status":"not_due"}';end if;
select * into w from fx_macro.wdi_recovery_windows where series_code=p_code and next_due<=now() order by case when state='success' then 1 else 0 end,year_start desc limit 1;
if not found then return '{"status":"not_due"}';end if;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','15000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
if m.metadata_checked_at is null then
 select * into h from fx_calendar_transport.http_get('https://api.worldbank.org/v2/indicator/'||p_code||'?format=json');
 if h.status<>200 or length(h.content)>50000 then raise exception 'WDI metadata transport %',h.status;end if;
 b:=h.content::jsonb;v:=b->1->0;
 if v->>'id' is distinct from p_code or v->'source'->>'id' is distinct from '2' or length(coalesce(v->>'sourceOrganization',''))<5 then raise exception 'WDI metadata identity';end if;
 update fx_macro.series set source_organization=v->>'sourceOrganization',metadata_checked_at=now() where provider=m.provider and indicator=m.indicator;
end if;
select * into h from fx_calendar_transport.http_get('https://api.worldbank.org/v2/country/all/indicator/'||p_code||'?source=2&format=json&date='||w.year_start||':'||w.year_end||'&per_page=3000');
body_bytes:=length(h.content);perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or body_bytes>2000000 then raise exception 'WDI window transport %',h.status;end if;
b:=h.content::jsonb;
if jsonb_typeof(b->1) is distinct from 'array' or (b->0->>'pages')::int is distinct from 1 or b->0->>'sourceid' is distinct from '2' or (b->0->>'total')::int is distinct from jsonb_array_length(b->1) then raise exception 'WDI incomplete window';end if;
raw_n:=jsonb_array_length(b->1);
if raw_n<100*(w.year_end-w.year_start+1) or raw_n>3000 or exists(select 1 from jsonb_array_elements(b->1)x where x->'indicator'->>'id' is distinct from p_code or not coalesce(x->>'date'~'^[0-9]{4}$',false) or (x->>'date')::int not between w.year_start and w.year_end or jsonb_typeof(x->'value') not in ('number','null')) then raise exception 'WDI invalid window identity';end if;
if exists(select 1 from jsonb_array_elements(b->1)x where jsonb_typeof(x->'value')='number' and length(coalesce(x->>'countryiso3code',''))=3 group by x->>'countryiso3code',x->>'date' having count(*)>1) then raise exception 'WDI duplicate window';end if;
last_update:=(b->0->>'lastupdated')::date;
if last_update is null or last_update>current_date then raise exception 'WDI invalid source date';end if;
with incoming as materialized(
select e.area,make_date((x->>'date')::int,1,1) period,(x->>'value')::numeric value from jsonb_array_elements(b->1)x join fx_macro.economies e on e.iso3=x->>'countryiso3code' where jsonb_typeof(x->'value')='number'
),audit as(
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated)
select m.provider,i.area,m.indicator,i.period,o.value,i.value,o.source_updated,last_update from incoming i join public.macro_observations o on o.provider=m.provider and o.area=i.area and o.indicator=m.indicator and o.period=i.period where o.value is distinct from i.value and (o.source_updated is null or o.source_updated<=last_update) returning 1
),upserted as(
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series,source_updated)
select m.provider,i.area,m.indicator,i.period,i.value,'annual',m.unit,m.series_code,last_update from incoming i
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,source_updated=excluded.source_updated,fetched_at=now()
where (macro_observations.source_updated is null or macro_observations.source_updated<=excluded.source_updated) and (macro_observations.value,macro_observations.source_updated,macro_observations.unit,macro_observations.source_series) is distinct from (excluded.value,excluded.source_updated,excluded.unit,excluded.source_series) returning 1
) select (select count(*) from incoming),(select count(*) from upserted) into n,changed;
update fx_macro.wdi_recovery_windows set state='success',attempts=0,last_success=now(),last_status='success',raw_rows=raw_n,stored_rows=n,next_due=now()+case when w.year_end>=extract(year from current_date)::int-2 then interval '7 days' else interval '90 days' end where series_code=p_code and year_start=w.year_start;
select bool_and(state='success'),min(next_due) into complete,next_time from fx_macro.wdi_recovery_windows where series_code=p_code;
update fx_macro.jobs set state=case when complete then 'success' else 'pending' end,attempts=0,last_status=case when complete then 'success' else 'partitioned recovery in progress' end,last_success=case when complete then now() else last_success end,stored_rows=(select count(*) from public.macro_observations where provider=m.provider and indicator=m.indicator),source_updated=last_update,next_due=greatest(now()+interval '15 minutes',next_time) where series_code=p_code and not superseded;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values(p_code,w.year_start,w.year_end,'success',raw_n,n,changed,body_bytes);
return jsonb_build_object('status','success','series',p_code,'start',w.year_start,'end',w.year_end,'stored',n,'changed',changed,'complete',complete);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.wdi_recovery_windows set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where series_code=p_code and year_start=w.year_start;
update fx_macro.jobs set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where series_code=p_code and not superseded;
insert into fx_macro.runs(series_code,year_start,year_end,status,bytes) values(p_code,w.year_start,w.year_end,'retry',body_bytes);
return jsonb_build_object('status','retry','series',p_code,'start',w.year_start,'end',w.year_end,'reason',failure);
end;end $fn$;
create or replace function fx_macro.run_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j record;begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select series_code,year_start,year_end into j from fx_macro.jobs where not superseded and next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
if exists(select 1 from fx_macro.wdi_recovery_windows where series_code=j.series_code) then return fx_macro.import_wdi_recovery(j.series_code);end if;
return fx_macro.import_wdi(j.series_code,j.year_start,j.year_end);end $fn$;
revoke all on function fx_macro.import_wdi_recovery(text),fx_macro.run_due() from public,anon,authenticated,service_role;
commit;