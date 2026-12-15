begin;
CREATE OR REPLACE FUNCTION fx_macro.import_dol_claims()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare j fx_macro.dol_job%rowtype;h record;doc xml;this_year int;start_year int;full_archive boolean;raw_n int;initial_n int;continued_n int;latest_initial date;latest_continued date;changed int;failure text;
begin
if not pg_try_advisory_xact_lock(hashtextextended('fx-macro-dol-claims',0)) then return '{"status":"busy"}';end if;
if not exists(select 1 from fx_macro.collection_control where singleton and enabled) then return '{"status":"paused"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select * into j from fx_macro.dol_job where singleton;
if j.next_due>now() then return '{"status":"not_due"}';end if;
this_year:=extract(year from current_date)::int;
full_archive:=j.last_full is null or j.last_full<now()-interval '90 days';
start_year:=case when full_archive then 2000 else greatest(2000,this_year-2) end;
begin
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','20000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into h from fx_calendar_transport.http_post('https://oui.doleta.gov/unemploy/wkclaims/report.asp','level=us&final_yr='||(this_year+1)||'&strtdate='||start_year||'&enddate='||this_year||'&filetype=xml&submit=Submit','application/x-www-form-urlencoded');
perform fx_calendar_transport.http_reset_curlopt();
if h.status<>200 or h.content_type not ilike '%xml%' or length(h.content)>2000000 or h.content~*'<![[:space:]]*(DOCTYPE|ENTITY)' then raise exception 'DOL invalid transport %',h.status;end if;
doc:=xmlparse(document h.content);
if not xpath_exists('/r539cyNational',doc) then raise exception 'DOL root mismatch';end if;
if exists(select 1 from xmltable('/r539cyNational/week' passing doc columns d text path 'weekEnded',a text path 'InitialClaims/SA',b text path 'ContinuedClaims/SA') w where not coalesce(d~'^[0-9]{2}/[0-9]{2}/[0-9]{4}$',false) or extract(dow from to_date(d,'MM/DD/YYYY'))<>6 or (extract(year from to_date(d,'MM/DD/YYYY')) not between start_year and this_year+1 or (extract(year from to_date(d,'MM/DD/YYYY'))>this_year and (coalesce(trim(replace(a,chr(160),'')),'')<>'' or coalesce(trim(replace(b,chr(160),'')),'')<>''))) or (coalesce(trim(replace(a,chr(160),'')),'')<>'' and a!~'^[0-9]+(,[0-9]{3})*$') or (coalesce(trim(replace(b,chr(160),'')),'')<>'' and b!~'^[0-9]+(,[0-9]{3})*$')) then raise exception 'DOL row identity';end if;
if exists(select 1 from xmltable('/r539cyNational/week' passing doc columns d text path 'weekEnded') w group by d having count(*)>1) then raise exception 'DOL duplicate week';end if;
with weeks as materialized(select to_date(d,'MM/DD/YYYY') period,case when a~'^[0-9]+(,[0-9]{3})*$' then replace(a,',','')::numeric end initial_value,case when b~'^[0-9]+(,[0-9]{3})*$' then replace(b,',','')::numeric end continued_value from xmltable('/r539cyNational/week' passing doc columns d text path 'weekEnded',a text path 'InitialClaims/SA',b text path 'ContinuedClaims/SA') w)
select count(*),count(initial_value),count(continued_value),max(period) filter(where initial_value is not null),max(period) filter(where continued_value is not null) into raw_n,initial_n,continued_n,latest_initial,latest_continued from weeks;
if initial_n<(this_year-start_year)*50 or continued_n<(this_year-start_year)*50 or latest_initial is null or latest_continued is null or latest_initial>current_date or latest_continued>current_date or latest_initial<current_date-28 or latest_continued<current_date-35 then raise exception 'DOL archive completeness or freshness';end if;
with weeks as materialized(select to_date(d,'MM/DD/YYYY') period,case when a~'^[0-9]+(,[0-9]{3})*$' then replace(a,',','')::numeric end initial_value,case when b~'^[0-9]+(,[0-9]{3})*$' then replace(b,',','')::numeric end continued_value from xmltable('/r539cyNational/week' passing doc columns d text path 'weekEnded',a text path 'InitialClaims/SA',b text path 'ContinuedClaims/SA') w),incoming as materialized(
select 'initial_claims' indicator,period,initial_value value,'ETA539/InitialClaims/SA' code from weeks where initial_value is not null union all select 'continuing_claims',period,continued_value,'ETA539/ContinuedClaims/SA' from weeks where continued_value is not null
),audit as(
insert into fx_macro.revisions(provider,area,indicator,period,previous_value,new_value,previous_source_updated,new_source_updated) select 'US DOL','US',i.indicator,i.period,o.value,i.value,o.source_updated,null from incoming i join public.macro_observations o on o.provider='US DOL' and o.area='US' and o.indicator=i.indicator and o.period=i.period where o.value is distinct from i.value returning 1
),upserted as(
insert into public.macro_observations(provider,area,indicator,period,value,frequency,unit,source_series) select 'US DOL','US',indicator,period,value,'weekly','claims',code from incoming
on conflict(provider,area,indicator,period) do update set value=excluded.value,frequency=excluded.frequency,unit=excluded.unit,source_series=excluded.source_series,fetched_at=now() where macro_observations.value is distinct from excluded.value returning 1
) select count(*) into changed from upserted;
update fx_macro.dol_job set state='success',attempts=0,last_success=now(),last_full=case when full_archive then now() else last_full end,last_status='success',stored_rows=(select count(*) from public.macro_observations where provider='US DOL'),next_due=now()+interval '1 day' where singleton;
insert into fx_macro.runs(series_code,year_start,year_end,status,raw_rows,stored_rows,changed_rows,bytes) values('DOL/weekly-claims',start_year,this_year,'success',raw_n,initial_n+continued_n,changed,length(h.content));
return jsonb_build_object('status','success','start_year',start_year,'initial',initial_n,'continued',continued_n,'changed',changed,'latest_initial',latest_initial,'latest_continued',latest_continued);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();failure:=left(SQLSTATE||':'||SQLERRM,180);
update fx_macro.dol_job set state='retry',attempts=attempts+1,last_status=failure,next_due=now()+make_interval(mins=>least(1440,60*(1<<least(attempts,4)))) where singleton;
insert into fx_macro.runs(series_code,year_start,year_end,status) values('DOL/weekly-claims',start_year,this_year,'retry');
return jsonb_build_object('status','retry','reason',failure);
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
'recent_revisions',(select coalesce(jsonb_agg(to_jsonb(x) order by x.detected_at desc),'[]') from (select provider,area,indicator,period,previous_value,new_value,detected_at from fx_macro.revisions order by detected_at desc limit 30)x));
end $function$;
create or replace function fx_macro.admin_retry(p_code text) returns boolean language plpgsql security definer set search_path=pg_catalog as $fn$
declare changed boolean:=false;begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
update fx_macro.jobs set next_due=now() where series_code=p_code and not superseded and state='retry' and next_due<=now();changed:=found;
update fx_macro.ecb_jobs set next_due=now() where series_code=p_code and state='retry' and next_due<=now();changed:=changed or found;
update fx_macro.bls_jobs set next_due=now() where 'BLS/bulk/'||year_start=p_code and state='retry' and next_due<=now();changed:=changed or found;
update fx_macro.dol_job set next_due=now() where singleton and p_code='DOL/weekly-claims' and state='retry' and next_due<=now();return changed or found;
end $fn$;
revoke all on function fx_macro.import_dol_claims() from public,anon,authenticated,service_role;
revoke all on function fx_macro.admin_retry(text) from public,anon;
-- Retry a corrected parser once, without resetting other provider backoff or failure counts.
update fx_macro.dol_job set next_due=now() where singleton and state='retry' and last_status='P0001:DOL row identity';
commit;