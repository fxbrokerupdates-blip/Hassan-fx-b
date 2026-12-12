begin;
-- Existing public legacy history remains untouched. Compare like-for-like monthly policy
-- rates or annual WDI data, never interpolate a missing observation or combine frequencies.
create or replace view public.macro_global_indicators with(security_invoker=true) as
select i.key,i.label,i.category,i.target,s.series_label,s.frequency,s.unit,s.rights_url,s.source_organization,
coalesce(o.observations,0) observations,coalesce(o.economies,0) economies,o.first_period,o.last_period
from fx_macro.indicators i left join fx_macro.series s on s.indicator=(case when i.key='policy_rate' then 'policy_rate_monthly' else i.key end)
and s.provider=(case when i.key='policy_rate' or i.key='policy_rate_monthly' then 'BIS' else 'World Bank' end) and s.enabled and s.metadata_checked_at is not null
left join (select indicator,count(*) observations,count(distinct area) economies,min(period) first_period,max(period) last_period from public.macro_observations where ((provider='World Bank' and frequency='annual') or (provider='BIS' and indicator='policy_rate_monthly' and frequency='monthly')) and source_series is not null group by indicator) o on o.indicator=s.indicator
where i.key<>'policy_rate_monthly';
create or replace view public.macro_global_economies with(security_invoker=true) as
select e.area,e.iso3,e.label,e.kind,e.region,e.currency,coalesce(o.observations,0) observations
from fx_macro.economies e left join (select area,count(*) observations from public.macro_observations where source_series is not null and provider in ('World Bank','BIS') group by area) o on o.area=e.area;
create or replace function public.macro_global_history(p_areas text,p_indicator text,p_start date,p_end date)
returns table(area text,period date,value numeric,frequency text,unit text,source_series text,source_updated date,published_at timestamptz,series_label text,rights_url text,source_organization text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare areas text[];selected_indicator text;selected_provider text;selected_frequency text;
begin
 if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
 areas:=string_to_array(p_areas,',');
 if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
 selected_indicator:=case when p_indicator='policy_rate' then 'policy_rate_monthly' else p_indicator end;
 selected_provider:=case when p_indicator in ('policy_rate','policy_rate_monthly') then 'BIS' else 'World Bank' end;
 selected_frequency:=case when selected_provider='BIS' then 'monthly' else 'annual' end;
 return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization
 from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
 where o.provider=selected_provider and o.frequency=selected_frequency and o.indicator=selected_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $fn$;
-- WDI and BIS collection share the same capacity ceiling; no unlimited archive growth.
create or replace function fx_macro.run_due() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j record;
begin
if not pg_try_advisory_xact_lock(719000992) then return '{"status":"busy"}';end if;
if pg_database_size(current_database())>350000000 then return '{"status":"capacity_gate"}';end if;
select series_code,year_start,year_end into j from fx_macro.jobs where not superseded and next_due<=now() order by next_due,series_code limit 1;
if not found then return '{"status":"not_due"}';end if;
return fx_macro.import_wdi(j.series_code,j.year_start,j.year_end);
end $fn$;
revoke all on function fx_macro.run_due() from public,anon,authenticated,service_role;
-- Preserve failed backfill evidence instead of scheduling a known oversized statement.
update fx_macro.bis_jobs set state='retry',last_status='Full daily history exceeds statement-time budget; monthly history retained',next_due='infinity' where mode='backfill' and state<>'success';
commit;