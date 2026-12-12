begin;
-- Explicit source priority, with observed coverage as tie-breaker. No indicator-specific provider routing.
alter table fx_macro.series add column comparison_priority integer not null default 100 check(comparison_priority between 1 and 1000);
grant select(comparison_priority) on fx_macro.series to anon,authenticated;
create or replace view public.macro_global_indicators with(security_invoker=true) as
SELECT i.key,
    i.label,
    i.category,
    i.target,
    s.series_label,
    s.frequency,
    s.unit,
    s.rights_url,
    s.source_organization,
    COALESCE(s.observations, 0::bigint) AS observations,
    COALESCE(s.economies, 0::bigint) AS economies,
    s.first_period,
    s.last_period
   FROM fx_macro.indicators i
     LEFT JOIN LATERAL ( SELECT m.series_label,
            m.frequency,
            m.unit,
            m.rights_url,
            m.source_organization,
            o.observations,
            o.economies,
            o.first_period,
            o.last_period
           FROM fx_macro.series m
             LEFT JOIN ( SELECT macro_observations.provider,
                    macro_observations.indicator,
                    macro_observations.frequency,
                    macro_observations.unit,
                    macro_observations.source_series,
                    count(*) AS observations,
                    count(DISTINCT macro_observations.area) AS economies,
                    min(macro_observations.period) AS first_period,
                    max(macro_observations.period) AS last_period
                   FROM macro_observations
                  WHERE macro_observations.source_series IS NOT NULL
                  GROUP BY macro_observations.provider, macro_observations.indicator, macro_observations.frequency, macro_observations.unit, macro_observations.source_series) o ON o.provider = m.provider AND o.indicator = m.indicator AND o.frequency = m.frequency AND o.unit = m.unit AND o.source_series = m.series_code
          WHERE m.indicator =
                CASE
                    WHEN i.key = 'policy_rate'::text THEN 'policy_rate_monthly'::text
                    ELSE i.key
                END AND m.enabled AND m.metadata_checked_at IS NOT NULL
          ORDER BY (COALESCE(o.observations,0)>0) DESC, m.comparison_priority ASC, (COALESCE(o.economies,0)) DESC, (COALESCE(o.observations,0)) DESC, m.provider,m.series_code
         LIMIT 1) s ON true
  WHERE i.key <> 'policy_rate_monthly'::text;
CREATE OR REPLACE FUNCTION public.macro_global_history(p_areas text, p_indicator text, p_start date, p_end date)
 RETURNS TABLE(area text, period date, value numeric, frequency text, unit text, source_series text, source_updated date, published_at timestamp with time zone, series_label text, rights_url text, source_organization text)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
declare areas text[];selected_indicator text;selected_provider text;selected_code text;selected_frequency text;selected_unit text;
begin
if p_areas is null or p_areas!~'^[A-Z0-9]{2,3}(,[A-Z0-9]{2,3}){0,3}$' or p_indicator is null or p_indicator!~'^[a-z][a-z0-9_]{1,63}$' or p_start is null or p_end is null or p_start<date '1960-01-01' or p_end>current_date or p_end<p_start then raise exception 'Invalid comparison request' using errcode='22023';end if;
areas:=string_to_array(p_areas,',');
if cardinality(areas)<>(select count(distinct x) from unnest(areas) x) then raise exception 'Duplicate economy selection' using errcode='22023';end if;
selected_indicator:=case when p_indicator='policy_rate' then 'policy_rate_monthly' else p_indicator end;
if exists(select 1 from unnest(areas) x where not exists(select 1 from fx_macro.economies e where e.area=x)) or not exists(select 1 from fx_macro.indicators i where i.key=selected_indicator) then raise exception 'Unknown economy or indicator' using errcode='22023';end if;
select m.provider,m.series_code,m.frequency,m.unit into selected_provider,selected_code,selected_frequency,selected_unit
from fx_macro.series m left join lateral(select count(*) observations,count(distinct o.area) economies from public.macro_observations o where o.provider=m.provider and o.indicator=m.indicator and o.frequency=m.frequency and o.unit=m.unit and o.source_series=m.series_code) z on true
where m.indicator=selected_indicator and m.enabled and m.metadata_checked_at is not null order by (z.observations>0) desc,m.comparison_priority asc,z.economies desc,z.observations desc,m.provider,m.series_code limit 1;
return query select o.area,o.period,o.value,o.frequency,o.unit,o.source_series,o.source_updated,o.published_at,s.series_label,s.rights_url,s.source_organization from public.macro_observations o join fx_macro.series s on s.provider=o.provider and s.indicator=o.indicator and s.series_code=o.source_series and s.frequency=o.frequency and s.unit=o.unit
where o.provider=selected_provider and o.source_series=selected_code and o.frequency=selected_frequency and o.unit=selected_unit and o.indicator=selected_indicator and o.area=any(areas) and o.period between p_start and p_end and s.enabled and s.metadata_checked_at is not null order by o.period,o.area;
end $function$;
commit;