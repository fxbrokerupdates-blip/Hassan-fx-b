"""Actual provider-to-database scheduler acceptance, isolated stack only."""
import os,json,subprocess,urllib.request,urllib.error
def sql(q):
 return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],text=True).strip()
assert os.environ.get("FX_ISOLATED_STACK")=="1"
assert os.environ["NEXT_PUBLIC_SUPABASE_URL"]=="http://localhost:54321"
assert os.environ["CRON_SECRET"]=="local-cron-secret-0123456789abcdef"
url="http://localhost:3100/api/cron/run"
try:
 urllib.request.urlopen(url,timeout=10)
 raise AssertionError("Unauthorized scheduler accepted")
except urllib.error.HTTPError as e:
 assert e.code==401
sql("update scheduled_jobs set enabled=false")
request=urllib.request.Request(url,headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
failures=[]
initial_version=int(sql("select version from economic_calendar_version where id=1"))
for key,table,check in [
 ("bls_series_refresh","bls_series_latest","select count(distinct series) from bls_series_latest"),
 ("international_series_refresh","international_series_latest","select count(distinct series) from international_series_latest"),
 ("economic_secondary_refresh","economic_secondary_cache","select coalesce(max(jsonb_array_length(rows)),0) from economic_secondary_cache")
]:
 try:
  sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 minute',locked_until=null where key='"+key+"'")
  assert sql("select count(*) from scheduled_jobs where key='"+key+"' and enabled")=="1"
  with urllib.request.urlopen(request,timeout=150) as response: result=json.load(response)
  row=next((x for x in result["ran"] if x["key"]==key),None)
  count=int(sql("select count(*) from "+table))
  coverage=int(sql(check))
  print("REAL_COLLECTION",json.dumps({"job":key,"result":row,"stored":count,"coverage":coverage}),flush=True)
  assert row and row["ok"] and not row.get("skipped"),result
  assert count>0 and coverage>0
  if key=="bls_series_refresh": assert coverage==5
  if key=="international_series_refresh": assert coverage==4
  if key=="economic_secondary_refresh":
   assert int(sql("select count(distinct e->>'impact') from economic_secondary_cache c cross join lateral jsonb_array_elements(c.rows) e where e->>'impact' in ('high','medium','low')"))==3
   with urllib.request.urlopen("http://localhost:3100/economic-calendar?range=all",timeout=30) as response: html=response.read().decode()
   assert "Cached schedule" in html
  assert sql("select count(*) from job_execution_logs where job_key='"+key+"' and status='success'")!="0"
 except Exception as exc:
  failures.append(key)
  print("REAL_COLLECTION_FAILURE",key,str(exc),flush=True)
 finally:
  sql("update scheduled_jobs set enabled=false where key='"+key+"'")
assert not failures,failures
final_version=int(sql("select version from economic_calendar_version where id=1"))
assert final_version>initial_version,(initial_version,final_version)
print("REAL_COLLECTION_VERSION_SIGNAL",initial_version,final_version,flush=True)
