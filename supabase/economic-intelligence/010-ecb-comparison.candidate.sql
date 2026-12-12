begin;
create or replace view public.macro_global_indicators with(security_invoker=true) as
select i.key,i.label,i.category,i.target,s.series_label,s.frequency,s.unit,s.rights_url,s.source_organization,
coalesce(o.observations,0) observations,coalesce(o.economies,0) economies,o.first_period,o.last_period
from fx_macro.indicators i left join fx_macro.series s on s.indicator=(case when i.key='policy_rate' then 'policy_rate_monthly' else i.key end)
and s.provider=(case when i.key in ('policy_rate','policy_rate_monthly') then 'BIS' when i.key in ('deposit_rate','lending_facility_rate','bond_yield_2y','bond_yield_10y','bond_yield_spread') then 'ECB' else 'World Bank' end) and s.enabled and s.metadata_checked_at is not null
left join (select provider,indicator,frequency,source_series,count(*) observations,count(distinct area) economies,min(period) first_period,max(period) last_period from public.macro_observations where source_series is not null group by provider,indicator,frequency,source_series) o on o.indicator=s.indicator and o.provider=s.provider and o.frequency=s.frequency and o.source_series=s.series_code
where i.key<>'policy_rate_monthly';
create or replace view public.macro_global_economies with(security_invoker=true) as
select e.area,e.iso3,e.label,e.kind,e.region,e.currency,coalesce(o.observations,0) observations
from fx_macro.economies e left join (select area,count(*) observations from public.macro_observations where source_series is not null and provider in ('World Bank','BIS','ECB') group by area) o on o.area=e.area;
create or replace function public.macro_global_history(p_areas text,p_indicator text,p_start date,p_end date)
returns table(area text,period date,value numeric,frequency text,unit text,source_series text,source_updated date,published_at timestamptz,series_label text,rights_url text,source_organization text)
language plpgsql stable security invoker set search_path=pg_catalog as $fn$
declare areas text[];selected_indicator text;selected_provider text;selected_frequency text;
begin
 if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
 areas:=string_to_array(p_areas,',');
 if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
 selected_indicator:=case when p_indicator='policy_rate' then 'policy_rate_monthly' else p_indicator end;
 selected_provider:=case when p_indicator in ('policy_rate','policy_rate_monthly') then 'BIS' when p_indicator in ('deposit_rate','lending_facility_rate','bond_yield_2y','bond_yield_10y','bond_yield_spread') then 'ECB' else 'World Bank' end;
 selected_frequency:=case when selected_provider='BIS' then 'monthly' when selected_provider='ECB' then 'daily' else 'annual' end;
 return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization
 from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
 where o.provider=selected_provider and o.frequency=selected_frequency and o.indicator=selected_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $fn$;
commit;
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
'data_indicators',(select count(distinct o.indicator) from public.macro_observations o join fx_macro.indicators i on i.key=o.indicator and i.target),
'revisions',(select count(*) from fx_macro.revisions),
'database_bytes',pg_database_size(current_database()),'capacity_bytes',350000000,
'collection_enabled',(select enabled from fx_macro.collection_control where singleton),
'can_retry',coalesce(public.has_permission('jobs.manage'),false),
'jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'last_success',j.last_success,'next_due',j.next_due,'stored',j.stored_rows,'attempts',j.attempts) order by j.series_code),'[]') from fx_macro.jobs j join fx_macro.series s using(series_code) where not j.superseded),
'bis_jobs',(select coalesce(jsonb_agg(jsonb_build_object('mode',mode,'state',state,'stored',stored_rows,'last_success',last_success,'next_due',case when isfinite(next_due) then next_due else null end,'attempts',attempts,'status',last_status) order by mode),'[]') from fx_macro.bis_jobs),
'ecb_jobs',(select coalesce(jsonb_agg(jsonb_build_object('series',j.series_code,'label',s.series_label,'state',j.state,'stored',j.stored_rows,'last_success',j.last_success,'next_due',j.next_due,'status',j.last_status) order by j.series_code),'[]') from fx_macro.ecb_jobs j join fx_macro.series s using(series_code)),
'recent_revisions',(select coalesce(jsonb_agg(to_jsonb(x) order by x.detected_at desc),'[]') from (select provider,area,indicator,period,previous_value,new_value,detected_at from fx_macro.revisions order by detected_at desc limit 30)x));
end $function$
;
