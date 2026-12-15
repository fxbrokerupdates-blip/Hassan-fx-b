begin;
insert into fx_macro.providers(provider,rights_url,attribution) values('US DOL','https://www.dol.gov/general/aboutdol/website-policies','U.S. Department of Labor, Employment and Training Administration, weekly unemployment insurance claims') on conflict do nothing;
alter table public.macro_observations drop constraint macro_observations_provider_check;
alter table public.macro_observations add constraint macro_observations_provider_check check(provider in ('BIS','World Bank','ECB','BLS','US DOL')) not valid;
alter table public.macro_observations validate constraint macro_observations_provider_check;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) values
('US DOL','initial_claims','ETA539/InitialClaims/SA','weekly','claims','US national initial unemployment insurance claims, seasonally adjusted, week ended','https://oui.doleta.gov/unemploy/claims.asp','U.S. Department of Labor, Employment and Training Administration',now(),true),
('US DOL','continuing_claims','ETA539/ContinuedClaims/SA','weekly','claims','US national continued unemployment insurance claims, seasonally adjusted, week ended','https://oui.doleta.gov/unemploy/claims.asp','U.S. Department of Labor, Employment and Training Administration',now(),true)
on conflict(provider,indicator) do nothing;
create table fx_macro.dol_job(singleton boolean primary key default true check(singleton),state text not null default 'pending' check(state in ('pending','success','retry')),next_due timestamptz not null default now(),attempts int not null default 0,last_success timestamptz,last_full timestamptz,last_status text,stored_rows int);
insert into fx_macro.dol_job default values;
alter table fx_macro.dol_job enable row level security;
revoke all on fx_macro.dol_job from public,anon,authenticated,service_role;
create function fx_macro.import_dol_claims() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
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
if exists(select 1 from xmltable('/r539cyNational/week' passing doc columns d text path 'weekEnded',a text path 'InitialClaims/SA',b text path 'ContinuedClaims/SA') w where not coalesce(d~'^[0-9]{2}/[0-9]{2}/[0-9]{4}$',false) or extract(dow from to_date(d,'MM/DD/YYYY'))<>6 or extract(year from to_date(d,'MM/DD/YYYY')) not between start_year and this_year or (coalesce(trim(replace(a,chr(160),'')),'')<>'' and a!~'^[0-9]+(,[0-9]{3})*$') or (coalesce(trim(replace(b,chr(160),'')),'')<>'' and b!~'^[0-9]+(,[0-9]{3})*$')) then raise exception 'DOL row identity';end if;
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
end;end $fn$;
revoke all on function fx_macro.import_dol_claims() from public,anon,authenticated,service_role;
select cron.schedule('fx-macro-dol-isolated','37 * * * *','select fx_macro.import_dol_claims();');
commit;