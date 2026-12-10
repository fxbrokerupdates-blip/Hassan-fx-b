"""Actual concurrent PostgreSQL quota reservations; disposable DB only, no AI provider calls."""
import os,subprocess,concurrent.futures
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
assert uid
assert sql("select count(*) from ai_attempt_reservations")=="0"
old=sql("select enabled::text||','||global_daily_limit||','||global_monthly_limit||','||per_user_daily_limit from ai_provider_settings where id=1").split(",")
assert len(old)==4
try:
    sql("update ai_provider_settings set enabled=true,global_daily_limit=3,global_monthly_limit=3,per_user_daily_limit=2 where id=1")
    def reserve(_):return sql(f"set role service_role;select public.reserve_ai_attempt('{uid}',true)")
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:results=list(pool.map(reserve,range(8)))
    assert results.count("t")==2 and results.count("f")==6,results
    assert sql("set role service_role;select public.reserve_ai_attempt(null,false)")=="t"
    assert sql("set role service_role;select public.reserve_ai_attempt(null,false)")=="f"
    assert sql("select count(*) from ai_attempt_reservations")=="3"
    assert sql("select has_function_privilege('authenticated','public.reserve_ai_attempt(uuid,boolean)','execute')")=="f"
    assert sql("select has_function_privilege('anon','public.reserve_ai_attempt(uuid,boolean)','execute')")=="f"
    assert sql(f"set role service_role;select (public.ai_quota_status('{uid}')->>'user_used')")=="2"
    print("PASS concurrent actual database AI attempt reservation, per-member and global cap, private RPC, no external calls")
finally:
    sql("delete from ai_attempt_reservations")
    sql(f"update ai_provider_settings set enabled={old[0]},global_daily_limit={int(old[1])},global_monthly_limit={int(old[2])},per_user_daily_limit={int(old[3])} where id=1")
