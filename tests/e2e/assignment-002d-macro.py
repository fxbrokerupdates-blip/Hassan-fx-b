"""Exercise actual pinned PR103 admin RPCs after isolated schema rehearsal."""
import json,os,urllib.request,urllib.error,subprocess
BASE=os.environ["NEXT_PUBLIC_SUPABASE_URL"];assert BASE=="http://localhost:54321"
KEY=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
tokens=json.load(open("/tmp/fx-assignment002d-tokens.json"))
def call(fn,token,body):
 headers={"apikey":KEY,"Authorization":"Bearer "+(token or KEY),"Content-Type":"application/json"}
 try:
  with urllib.request.urlopen(urllib.request.Request(BASE+"/rest/v1/rpc/"+fn,data=json.dumps(body).encode(),headers=headers,method="POST"),timeout=15) as r:return r.status,json.load(r)
 except urllib.error.HTTPError as e:return e.code,json.load(e)
def ok(fn,body={}):
 code,d=call(fn,tokens["admin"],body);assert code==200,(fn,code,d);return d
def sql(q):return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
for token in (None,tokens["member"]):
 for fn,body in [("macro_admin_health",{}),("macro_admin_set_collection",{"p_enabled":False}),("macro_admin_retry",{"p_code":"NY.GDP.MKTP.CD"})]:
  code,d=call(fn,token,body);assert code in (401,403),(fn,code,d)
h=ok("macro_admin_health");assert h["target_indicators"]==63 and h["collection_enabled"] is True and h["can_retry"] is True
assert ok("macro_admin_set_collection",{"p_enabled":False}) is True
assert ok("macro_admin_health")["collection_enabled"] is False
assert json.loads(sql("select fx_macro.run_due()"))["status"]=="paused"
assert ok("macro_admin_set_collection",{"p_enabled":True}) is True
assert ok("macro_admin_health")["collection_enabled"] is True
print("PASS pinned PR103 real health, permission isolation, pause/resume and due-run guard",flush=True)
assert ok("macro_admin_retry",{"p_code":"NOT-APPROVED"}) is False
series=sql("select series_code from fx_macro.jobs where not superseded order by series_code limit 1")
assert series and all(c.isalnum() or c in ".-_" for c in series)
sql("update fx_macro.jobs set state='retry',next_due=now()+interval '1 hour' where series_code='"+series+"' and not superseded")
assert ok("macro_admin_retry",{"p_code":series}) is False
sql("update fx_macro.jobs set next_due=now()-interval '1 minute' where series_code='"+series+"' and not superseded")
assert ok("macro_admin_retry",{"p_code":series}) is True
assert sql("select count(*) from fx_macro.jobs where series_code='"+series+"' and state='retry' and next_due<=now()")=="1"
print("PASS pinned PR103 due-only retry, invalid series denial and persistent collection controls",flush=True)
# No collector was scheduled; actual import remains dependent on HTTP transport.
# Browser acceptance below uses actual RPCs, not response fixtures.
from playwright.sync_api import sync_playwright
from urllib.parse import urlsplit
with sync_playwright() as pw:
 browser=pw.chromium.launch()
 for width in (390,1440):
  ctx=browser.new_context(viewport={"width":width,"height":900})
  ctx.route("**/*",lambda r:r.continue_() if urlsplit(r.request.url).hostname in ("localhost","127.0.0.1") else r.abort())
  p=ctx.new_page();p.set_default_timeout(15000)
  p.goto("http://localhost:3100/pages/#/login",wait_until="domcontentloaded")
  p.locator("[data-auth-form]").wait_for()
  p.fill("[name=email]","admin@example.invalid");p.fill("[name=password]","IsolatedTest!12345");p.locator("[data-auth-form] button").click()
  p.locator(".ws-member-enterprise").wait_for()
  p.goto("http://localhost:3100/pages/#/admin/intelligence")
  p.locator("[data-macro-toggle]").wait_for()
  p.locator("[data-macro-toggle]").filter(has_text="Pause collection").click()
  p.locator("[data-macro-toggle]").filter(has_text="Resume collection").wait_for()
  assert sql("select enabled::text from fx_macro.collection_control where singleton")=="false"
  p.locator("[data-macro-toggle]").filter(has_text="Resume collection").click()
  p.locator("[data-macro-toggle]").filter(has_text="Pause collection").wait_for()
  assert sql("select enabled::text from fx_macro.collection_control where singleton")=="true"
  print("PASS browser "+str(width)+" PR103 real collection control persistence",flush=True)
  ctx.close()
 browser.close()
