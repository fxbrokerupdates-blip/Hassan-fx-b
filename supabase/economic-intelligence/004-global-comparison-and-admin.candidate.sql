begin;
insert into fx_macro.series(provider,indicator,series_code,frequency,unit,series_label,rights_url,enabled) values ('World Bank','imports','NE.IMP.GNFS.CD','annual','current USD','Imports of goods and services (current US$)','https://data.worldbank.org/indicator/NE.IMP.GNFS.CD',true),
('World Bank','current_account','BN.CAB.XOKA.CD','annual','current USD','Current account balance (BoP, current US$)','https://data.worldbank.org/indicator/BN.CAB.XOKA.CD',true),
('World Bank','household_consumption_growth','NE.CON.PRVT.KD.ZG','annual','annual percent','Households and NPISHs final consumption expenditure (annual % growth)','https://data.worldbank.org/indicator/NE.CON.PRVT.KD.ZG',true),
('World Bank','government_debt_gdp','GC.DOD.TOTL.GD.ZS','annual','percent of GDP','Central government debt, total (% of GDP)','https://data.worldbank.org/indicator/GC.DOD.TOTL.GD.ZS',true),
('World Bank','budget_balance','GC.NLD.TOTL.GD.ZS','annual','percent of GDP','Net lending (+) / net borrowing (-) (% of GDP)','https://data.worldbank.org/indicator/GC.NLD.TOTL.GD.ZS',true),
('World Bank','government_revenue','GC.REV.XGRT.GD.ZS','annual','percent of GDP','Revenue, excluding grants (% of GDP)','https://data.worldbank.org/indicator/GC.REV.XGRT.GD.ZS',true);
insert into fx_macro.jobs(series_code,year_start,year_end) select series_code,1960,extract(year from current_date)::int from fx_macro.series where provider='World Bank' and enabled on conflict do nothing;
create index macro_global_indicator_period_idx on public.macro_observations(indicator,provider,frequency,area,period);
-- Only public catalog and licensed, non-secret series metadata are visible.
grant usage on schema fx_macro to anon,authenticated;
grant select on fx_macro.indicators,fx_macro.economies to anon,authenticated;
grant select(provider,indicator,series_code,frequency,unit,series_label,rights_url,source_organization,metadata_checked_at,enabled) on fx_macro.series to anon,authenticated;
create policy macro_indicator_read on fx_macro.indicators for select to anon,authenticated using(true);
create policy macro_economy_read on fx_macro.economies for select to anon,authenticated using(true);
create policy macro_series_metadata_read on fx_macro.series for select to anon,authenticated using(enabled and metadata_checked_at is not null);
create view public.macro_global_indicators with(security_invoker=true) as
select i.key,i.label,i.category,i.target,s.series_label,s.frequency,s.unit,s.rights_url,s.source_organization,
coalesce(o.observations,0) observations,coalesce(o.economies,0) economies,o.first_period,o.last_period
from fx_macro.indicators i left join fx_macro.series s on s.indicator=i.key and s.provider='World Bank' and s.enabled and s.metadata_checked_at is not null
left join (select indicator,count(*) observations,count(distinct area) economies,min(period) first_period,max(period) last_period from public.macro_observations where provider='World Bank' and frequency='annual' and source_series is not null group by indicator) o on o.indicator=i.key;
create view public.macro_global_economies with(security_invoker=true) as
select e.area,e.iso3,e.label,e.kind,e.region,e.currency,coalesce(o.observations,0) observations
from fx_macro.economies e left join (select area,count(*) observations from public.macro_observations where provider='World Bank' and frequency='annual' and source_series is not null group by area) o on o.area=e.area;
revoke all on public.macro_global_indicators,public.macro_global_economies from public,anon,authenticated,service_role;
grant select on public.macro_global_indicators,public.macro_global_economies to anon,authenticated;
create function public.macro_global_history(p_areas text,p_indicator text,p_start date,p_end date)
returns table(area text,period date,value numeric,frequency text,unit text,source_series text,source_updated date,published_at timestamptz,series_label text,rights_url text,source_organization text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare areas text[];
begin
 if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
 areas:=string_to_array(p_areas,',');
 if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
 return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization
 from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
 where o.provider='World Bank' and o.frequency='annual' and o.indicator=p_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $fn$;
revoke all on function public.macro_global_history(text,text,date,date) from public,anon,authenticated,service_role;
grant execute on function public.macro_global_history(text,text,date,date) to anon,authenticated;
-- Admin health reads only sanitized aggregates and job metadata. The privileged functions
-- stay in the non-exposed schema and enforce the existing application permission checks.
create function fx_macro.admin_health() returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not(coalesce(public.has_permission('health.view'),false) or coalesce(public.has_permission('jobs.manage'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
return jsonb_build_object('observations',(select count(*) from public.macro_observations),'economies',(select count(distinct o.area) from public.macro_observations o join fx_macro.economies e using(area) where e.kind<>'regional_aggregate'),'target_indicators',(select count(*) from fx_macro.indicators where target),'data_indicators',(select count(distinct o.indicator) from public.macro_observations o join fx_macro.indicators i on i.key=o.indicator and i.target),'revisions',(select count(*) from fx_macro.revisions),'database_bytes',pg_database_size(current_database()),'can_retry',coalesce(public.has_permission('jobs.manage'),false),'jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'last_success',j.last_success,'next_due',j.next_due,'stored',j.stored_rows,'attempts',j.attempts) order by j.series_code),'[]') from fx_macro.jobs j join fx_macro.series s using(series_code) where not j.superseded));
end $fn$;
create function fx_macro.admin_retry(p_code text) returns boolean language plpgsql security definer set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not coalesce(public.has_permission('jobs.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
-- No request fanout or backoff bypass. A failed job may be brought forward only
-- once its existing retry deadline has elapsed.
update fx_macro.jobs set next_due=now() where series_code=p_code and not superseded and state='retry' and next_due<=now();
return found;
end $fn$;
revoke all on function fx_macro.admin_health(),fx_macro.admin_retry(text) from public,anon,authenticated,service_role;
grant execute on function fx_macro.admin_health(),fx_macro.admin_retry(text) to authenticated;
create function public.macro_admin_health() returns jsonb language sql stable security invoker set search_path=pg_catalog as $$select fx_macro.admin_health()$$;
create function public.macro_admin_retry(p_code text) returns boolean language sql security invoker set search_path=pg_catalog as $$select fx_macro.admin_retry(p_code)$$;
revoke all on function public.macro_admin_health(),public.macro_admin_retry(text) from public,anon,authenticated,service_role;
grant execute on function public.macro_admin_health(),public.macro_admin_retry(text) to authenticated;
commit;