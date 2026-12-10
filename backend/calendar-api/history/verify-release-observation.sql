\set ON_ERROR_STOP on
BEGIN;
INSERT INTO fx_calendar_history.release_observation
(provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
VALUES
('BEA','USD','real-gdp-saar','2026-Q3','advance','2026-10-29T12:30Z','2026-10-29T12:31Z','actual','Real GDP SAAR','3.4%','https://www.bea.gov/news/test-fixture-a','official_storage_authorized'),
('BEA','USD','real-gdp-saar','2026-Q3','second','2026-11-25T13:30Z','2026-11-25T13:31Z','actual','Real GDP SAAR','4.3%','https://www.bea.gov/news/test-fixture-b','official_storage_authorized'),
('BEA','USD','real-gdp-saar','2026-Q3','second','2026-11-25T13:30Z','2026-11-25T13:31Z','previous','Real GDP SAAR','3.4%','https://www.bea.gov/news/test-fixture-a','official_storage_authorized');
DO $$
BEGIN
 IF (SELECT count(*) FROM fx_calendar_history.release_observation)<>3 THEN RAISE EXCEPTION 'vintages not preserved'; END IF;
 IF has_schema_privilege('anon','fx_calendar_history','USAGE') OR has_schema_privilege('authenticated','fx_calendar_history','USAGE') THEN RAISE EXCEPTION 'schema exposed'; END IF;
 IF has_table_privilege('anon','fx_calendar_history.release_observation','SELECT') OR has_table_privilege('authenticated','fx_calendar_history.release_observation','INSERT') THEN RAISE EXCEPTION 'table exposed'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='fx_calendar_history.release_observation'::regclass) THEN RAISE EXCEPTION 'RLS missing'; END IF;
 BEGIN
  INSERT INTO fx_calendar_history.release_observation (provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
  SELECT provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy FROM fx_calendar_history.release_observation LIMIT 1;
  RAISE EXCEPTION 'duplicate accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 BEGIN
  INSERT INTO fx_calendar_history.release_observation (provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
  SELECT 'Unlicensed consensus',currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy FROM fx_calendar_history.release_observation LIMIT 1;
  RAISE EXCEPTION 'unapproved provider accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
  INSERT INTO fx_calendar_history.release_observation (provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,source_policy)
  SELECT provider,currency,series_key,reference_period,release_stage,released_at,released_at-interval '1 minute',value_kind,metric,value_text,source_url,source_policy FROM fx_calendar_history.release_observation LIMIT 1;
  RAISE EXCEPTION 'pre-release observation accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;
ROLLBACK;
