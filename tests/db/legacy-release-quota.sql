-- Validate exact multiset, including same-timestamp duplicates and null users.
do $quota$
begin
 if (select count(*) from public.ai_attempt_reservations)<>3 then raise exception 'Wrong reservation count'; end if;
 if exists((select user_id,created_at from public.ai_attempt_reservations except all select user_id,created_at from public.ai_usage_logs where status<>'not_configured' and created_at>=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC')
 union all
 (select user_id,created_at from public.ai_usage_logs where status<>'not_configured' and created_at>=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC' except all select user_id,created_at from public.ai_attempt_reservations)) then raise exception 'Historical usage backfill mismatch'; end if;
 if (select count(*) from public.ai_usage_logs where feature='legacy_release_fixture')<>5 then raise exception 'Historical AI logs changed'; end if;
 if has_table_privilege('anon','public.ai_attempt_reservations','SELECT') or has_table_privilege('authenticated','public.ai_attempt_reservations','INSERT') or has_function_privilege('authenticated','public.reserve_ai_attempt(uuid,boolean)','EXECUTE') or not has_function_privilege('service_role','public.reserve_ai_attempt(uuid,boolean)','EXECUTE') then raise exception 'AI budget grant regression'; end if;
 if not (select relrowsecurity from pg_class where oid='public.ai_attempt_reservations'::regclass) then raise exception 'AI reservation RLS missing'; end if;
end $quota$;
