"""Real publisher transport + actual isolated scheduler and database, never production."""
import os, json, subprocess, urllib.request, urllib.error
def sql(q):
 return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],text=True).strip()
assert os.environ.get("FX_ISOLATED_STACK")=="1"
assert os.environ["NEXT_PUBLIC_SUPABASE_URL"]=="http://localhost:54321"
assert os.environ["CRON_SECRET"]=="local-cron-secret-0123456789abcdef"
url="http://localhost:3100/api/cron/run"
try:
 urllib.request.urlopen(url,timeout=10)
 raise AssertionError("Unauthorized scheduler request succeeded")
except urllib.error.HTTPError as e: assert e.code==401
sql("update scheduled_jobs set enabled=false")
for provider,key in [("BEA","economic_calendar_bea_refresh"),("BLS","economic_calendar_refresh")]:
 sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 minute',locked_until=null where key='"+key+"'")
 assert sql("select count(*) from scheduled_jobs where key='"+key+"' and enabled")=="1"
 req=urllib.request.Request(url,headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
 with urllib.request.urlopen(req,timeout=120) as res: result=json.load(res)
 sql("update scheduled_jobs set enabled=false where key='"+key+"'")
 row=next((x for x in result["ran"] if x["key"]==key),None)
 assert row and not row.get("skipped"),result
 health=sql("select coalesce(last_status,'')||'|'||record_count from economic_calendar_source_health where source='"+provider+"'")
 count=int(sql("select count(*) from economic_calendar_collected where provider='"+provider+"'"))
 print("LIVE_CALENDAR",json.dumps({"provider":provider,"result":row,"health":health,"stored":count}),flush=True)
 if row["ok"]:
  assert count>0 and health.startswith("success|")
  assert int(sql("select count(*) from economic_calendar_revisions r join economic_calendar_collected c on c.uid=r.uid where c.provider='"+provider+"'"))>=count
  before=sql("select count(*) from economic_calendar_revisions")
  sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 minute',locked_until=null where key='"+key+"'")
  with urllib.request.urlopen(req,timeout=120) as res: replay=json.load(res)
  sql("update scheduled_jobs set enabled=false where key='"+key+"'")
  replayrow=next(x for x in replay["ran"] if x["key"]==key)
  assert replayrow["ok"] and replayrow["details"]["changed"]==0,replay
  assert sql("select count(*) from economic_calendar_revisions")==before
  with urllib.request.urlopen("http://localhost:3100/economic-calendar",timeout=20) as res: html=res.read().decode()
  assert provider+" automatic collection: " in html
  print("LIVE_CALENDAR_ACCEPTED",provider,count,flush=True)
 else:
  assert health.startswith("failed|")
  print("LIVE_CALENDAR_BLOCKED",provider,flush=True)
