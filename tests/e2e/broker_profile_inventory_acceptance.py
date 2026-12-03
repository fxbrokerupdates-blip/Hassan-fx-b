"""Exercise every active public inventory identity in disposable CI, never production."""
import json,os,subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
 return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
def lit(x): return "'"+str(x).replace("'","''")+"'"
rows=json.loads((Path(__file__).parents[2]/"research/broker-profile-inventory-2026-12-04.json").read_text())
assert len(rows)==100 and len({r["slug"] for r in rows})==100
for r in rows:
 research=r["research"] or {}
 # These rows are isolated test copies of publicly listed identities, not production writes.
 sql("insert into brokers(slug,name,website_url,profile_facts,is_sample) values ("+lit(r["slug"])+","+lit(r["name"])+","+(lit(research["url"]) if research.get("url") else "null")+","+lit(json.dumps(research.get("facts",[])))+"::jsonb,false) on conflict(slug) do update set profile_facts=excluded.profile_facts")
out=Path(os.environ["FX_DESKTOP_ARTIFACTS"])/"broker-profiles"
out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
 browser=p.chromium.launch()
 page=browser.new_page(viewport={"width":1440,"height":900})
 for r in rows:
  response=page.goto("http://localhost:3100/brokers/"+r["slug"],wait_until="domcontentloaded")
  assert response and response.status==200,r["slug"]
  expect(page.locator("#broker-profile-facts")).to_be_visible()
  assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),r["slug"]
 for w in (390,430,1024,1280,1366,1440,1920):
  page.set_viewport_size({"width":w,"height":900})
  for slug in ("ic-markets","cfi","activtrades"):
   page.goto("http://localhost:3100/brokers/"+slug)
   expect(page.locator("#broker-profile-facts")).to_be_visible()
   assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),(w,slug)
   page.screenshot(path=str(out/f"profile-{w}-{slug}.png"),full_page=True,animations="disabled")
 assert page.goto("http://localhost:3100/brokers/unknown-profile-fixture").status==404
 browser.close()
print("PASS 100 inventory profile routes and 21 responsive profile checks")
