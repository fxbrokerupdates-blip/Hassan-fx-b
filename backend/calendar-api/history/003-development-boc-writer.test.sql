-- Isolated/development acceptance; no fixture rows may persist.
DO $test$
DECLARE
  page text := '<table id="target-table"><thead>Target (%) Change (%)</thead><tbody><tr><th data-date="2099-12-09">December 9, 2099</th><td>2.75</td><td>+0.25</td></tr><tr><th data-date="2099-10-28">October 28, 2099</th><td>2.50</td><td>+0.25</td></tr></tbody></table>';
  doc jsonb; r integer; rejected boolean; role_name text;
BEGIN
  doc:=jsonb_build_object('schema',1,'generatedAt',clock_timestamp(),'events',jsonb_build_array(jsonb_build_object('provider','Bank of Canada','currency','CAD','name','Bank of Canada interest rate announcement','date','2099-12-09','utc','2099-12-09T14:45:00Z','cancelled',false,'scheduleUnconfirmed',false)));
  r:=fx_calendar_history.ingest_boc_policy(doc,page);
  IF r<>0 THEN RAISE EXCEPTION 'Future event accepted'; END IF;
  rejected:=false;
  BEGIN PERFORM fx_calendar_history.ingest_boc_policy(jsonb_set(doc,'{generatedAt}',to_jsonb(clock_timestamp()-interval '2 days')),page);
  EXCEPTION WHEN OTHERS THEN IF SQLERRM='Stale calendar response' THEN rejected:=true; ELSE RAISE; END IF; END;
  IF NOT rejected THEN RAISE EXCEPTION 'Stale response accepted'; END IF;
  rejected:=false;
  BEGIN PERFORM fx_calendar_history.ingest_boc_policy(doc,'<html>missing table</html>');
  EXCEPTION WHEN OTHERS THEN IF SQLERRM='Invalid policy table' THEN rejected:=true; ELSE RAISE; END IF; END;
  IF NOT rejected THEN RAISE EXCEPTION 'Malformed table accepted'; END IF;
  IF EXISTS(SELECT 1 FROM fx_calendar_history.release_observation WHERE provider='Bank of Canada' AND reference_period='2099-12-09') THEN RAISE EXCEPTION 'Fixture leaked'; END IF;
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_function_privilege(role_name,'fx_calendar_history.collect_boc_policy()','EXECUTE') OR has_function_privilege(role_name,'fx_calendar_history.ingest_boc_policy(jsonb,text)','EXECUTE') THEN RAISE EXCEPTION 'Unapproved execution grant: %',role_name; END IF;
  END LOOP;
END $test$;
