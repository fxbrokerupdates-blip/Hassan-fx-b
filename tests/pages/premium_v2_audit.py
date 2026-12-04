"""Read-only real Chromium audit. Never submit authentication, write production data, or bypass login."""
import json, os, time
from pathlib import Path
from playwright.sync_api import sync_playwright
SITE=os.environ["AUDIT_SITE"]
BASE="https://www.forexbrokerupdates.com/pages/" if SITE=="live" else "http://127.0.0.1:8765/pages/"
OUT=Path("audit-evidence")/SITE/os.environ["AUDIT_GROUP"]; OUT.mkdir(parents=True,exist_ok=True)
GROUP=os.environ["AUDIT_GROUP"]
WIDTHS=[1024,1280,1366,1440,1536,1648,1920] if GROUP=="desktop" else [320,360,390,430]
ROUTES=[("home","/"),("brokers","/brokers"),("markets","/markets"),("news","/news"),("calendar","/economic-calendar"),("tools","/trading-tools"),("ib","/partnerships"),("workspace-guest","/dashboard")]
EXACT=[("home","/",1672,941),("brokers","/brokers",1672,941),("markets","/markets",1672,941),("news","/news",1536,1024),("calendar","/economic-calendar",1536,1024),("tools","/trading-tools",1536,1024),("ib","/partnerships",1536,1024)]
SECONDARY=["/broker-updates","/trading-updates","/free-tools","/brokers/compare","/broker-safety","/market-intelligence","/currency-strength","/central-banks","/economic-data","/trading-sessions","/ib-directory","/partnership-compare","/login","/signup","/forgot-password","/dashboard/saved","/admin"]
records=[]; failures=[]
with sync_playwright() as p:
 browser=p.chromium.launch(headless=True)
 def capture(name,route,w,h,exact=False):
  c=browser.new_context(viewport={"width":w,"height":h},device_scale_factor=1,has_touch=w<768,is_mobile=w<768,ignore_https_errors=False)
  c.route("**/*",lambda r:r.continue_() if r.request.method in ("GET","HEAD","OPTIONS") else r.abort())
  page=c.new_page(); errors=[];page.on("pageerror",lambda e:errors.append(str(e)[:500]))
  row={"page":name,"route":route,"width":w,"height":h,"exact":exact,"site":SITE}
  try:
   response=page.goto(BASE+"?audit="+os.environ["GITHUB_SHA"][:12]+"#"+route,wait_until="domcontentloaded",timeout=45000)
   if not response or not response.ok: raise AssertionError("Document HTTP failure")
   page.locator("main").wait_for(state="visible",timeout=15000)
   page.wait_for_function("() => !document.body.classList.contains('route-boot') && !document.querySelector('main .fx-route-loading')",timeout=30000)
   page.wait_for_timeout(1800)
   if name=="home":
    page.wait_for_function("() => !document.querySelector('#v2-home-rates') || !document.querySelector('#v2-home-rates').innerText.includes('Loading reference rates')",timeout=25000)
   page.evaluate("document.fonts.ready")
   row.update(page.evaluate("""() => ({title:document.querySelector('main h1')?.innerText||'',text:document.querySelector('main')?.innerText.slice(0,180)||'',docWidth:document.documentElement.scrollWidth,viewport:innerWidth,brokenImages:[...document.querySelectorAll('main img')].filter(x=>x.complete&&!x.naturalWidth).map(x=>x.getAttribute('src')).slice(0,10),premiumCss:[...document.querySelectorAll('link[rel=stylesheet]')].some(x=>x.href.includes('premium-v2.css')),hero:!!document.querySelector('.v2-hero'),dott:!!document.querySelector('.v2-dott')})"""))
   row["errors"]=errors
   filename=f"{name}-{w}x{h}"+("-reference" if exact else "")+".png"
   page.screenshot(path=str(OUT/filename),animations="disabled",timeout=25000)
   row["file"]=filename
   if row["docWidth"]>w+2: failures.append(f"{name} {w}: document overflow {row['docWidth']}")
   if errors: failures.append(f"{name} {w}: {errors}")
   if row["brokenImages"]:failures.append(f"{name} {w}: broken images")
   if name in [x[0] for x in ROUTES[:7]] and not row["hero"]:failures.append(f"{name} {w}: missing premium hero")
   if name!="home" and row["dott"]:failures.append(f"{name} {w}: unexpected Dott Plus promotion")
   if name=="workspace-guest":
    # The guest capture is never described as an authenticated workspace screenshot.
    if not ("login" in page.url.lower() or "sign in" in row["text"].lower() or "log in" in row["text"].lower() or "login" in row["text"].lower()):failures.append(f"{name} {w}: guest login gate not established")
   if SITE=="candidate" and name=="home":
    assert page.locator(".v2-dott a[href^=\"https:\"]").count()==0, "Unverified Dott Plus destination active"
    assert page.locator(".v2-social .inactive").count()>=2, "Placeholder social destinations must remain disabled"
   if SITE=="candidate" and name=="news":
    feature=page.locator(".v2-news-feature .news-card")
    if feature.count():
     color=feature.evaluate("el=>getComputedStyle(el).backgroundColor")
     assert color!="rgb(255, 255, 255)", "Feature background is white"
   if SITE=="candidate" and name=="tools":
    page.locator("#v2-quick-type").select_option("position-size")
    page.locator("#v2-quick-calc [name=balance]").fill("10000")
    page.locator("#v2-quick-calc [name=risk]").fill("1")
    page.locator("#v2-quick-calc [name=stop]").fill("30")
    page.locator("#v2-quick-calc button").click()
    assert "0.333333" in page.locator("#v2-quick-result").inner_text()
   if SITE=="candidate" and name=="ib":
    page.locator("#v2-ib-program-search").fill("no-such-isolated-program")
    assert "No programs match" in page.locator("#ib-cards").inner_text()
   if SITE=="candidate" and name=="calendar":
    page.locator('#v2-cal-filter select[name=range]').select_option('all')
    page.locator('#v2-cal-filter select[name=currency]').select_option('EUR')
    assert page.locator('#v2-cal-table').inner_text().find('ECB')>=0
    assert page.locator('#v2-cal-table tbody tr').count()>=1
   if SITE=="candidate" and name=="brokers":
    page.locator('#fx-broker-search').fill('fx-isolated-no-such-broker')
    assert 'No matching broker profiles' in page.locator('#results').inner_text()
  except Exception as e:
   row["failure"]=str(e)[:500]; failures.append(f"{name} {w}: {str(e)[:250]}")
  finally:
   records.append(row);c.close()
   print(json.dumps({"site":SITE,"page":name,"width":w,"ok":"failure" not in row,"docWidth":row.get("docWidth"),"title":row.get("title")}),flush=True)
 for w in WIDTHS:
  for name,route in ROUTES: capture(name,route,w,900 if w>=1024 else 844)
 if GROUP=="desktop":
  for name,route,w,h in EXACT:capture(name,route,w,h,True)
  for route in SECONDARY:capture("secondary-"+route.strip("/").replace("/","-"),route,1440,900)
 browser.close()
(OUT/"manifest.json").write_text(json.dumps({"sha":os.environ["GITHUB_SHA"],"site":SITE,"records":records,"failures":failures},indent=2))
print("AUDIT_TOTAL",len(records),"FAILURES",len(failures),flush=True)
for f in failures:print("AUDIT_FAILURE",f,flush=True)
if failures:raise SystemExit(1)
