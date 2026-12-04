"""Real static frontend acceptance on disposable loopback GoTrue/PostgREST/Postgres.
No production credentials, service keys, session files, or private production screenshots.
"""
import os, subprocess, json
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
assert os.environ.get("FX_ISOLATED_STACK")=="1"
assert os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100/pages/"
OUT=Path("isolated-pages-evidence");OUT.mkdir(exist_ok=True)
def sql(q):
 return subprocess.check_output(["psql","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],text=True).strip()
def guard(r):
 if r.request.url.startswith(("http://localhost:3100/","http://localhost:54321/","data:","blob:")):r.continue_()
 else:r.abort()
def nav(p,route):
 p.goto(BASE+"#"+route,wait_until="domcontentloaded")
 p.wait_for_function("() => !document.body.classList.contains('route-boot') && !document.querySelector('main .fx-route-loading')",timeout=25000)
def signup(p,email,name):
 nav(p,"/signup")
 p.locator('[name=full_name]').fill(name)
 p.locator('[name=email]').fill(email)
 p.locator('[name=password]').fill("PagesFixture123!")
 p.locator('[name=terms]').check()
 p.get_by_role("button",name="Create Free Account").click()
 expect(p.locator(".v2-work-hero")).to_be_visible(timeout=30000)
with sync_playwright() as p:
 browser=p.chromium.launch()
 member=browser.new_context(viewport={"width":1536,"height":1024},permissions=["clipboard-read","clipboard-write"])
 other=browser.new_context(viewport={"width":1440,"height":900})
 for ctx in (member,other):ctx.route("**/*",guard)
 m=member.new_page();o=other.new_page()
 signup(m,"pages-member@test.local","Isolated Member")
 signup(o,"pages-other@test.local","Isolated Other")
 uid=sql("select id from public.profiles where email='pages-member@test.local'")
 oid=sql("select id from public.profiles where email='pages-other@test.local'")
 assert uid and oid and uid!=oid
 sql("insert into news_articles(slug,title,news_type,status,published_at,is_sample,noindex) values ('pages-v2-isolated-story','Isolated acceptance story','broker','published',now(),false,true)")
 aid=sql("select id from news_articles where slug='pages-v2-isolated-story'")
 sql(f"insert into personal_trade_journal(user_id,symbol,side,opened_at,closed_at,entry_price,exit_price,lots,net_pnl,currency) values ('{uid}','EURUSD','buy',now()-interval '2 days',now()-interval '1 day',1.1,1.11,0.1,100,'USD'),('{uid}','GBPUSD','sell',now()-interval '1 day',now(),1.25,1.251,0.1,-10,'USD')")
 sql(f"insert into personal_watchlist(user_id,symbol) values ('{uid}','EURUSD')")
 m.reload(wait_until="domcontentloaded")
 expect(m.locator(".v2-work-hero")).to_be_visible(timeout=25000)
 try:
  expect(m.locator("#v2-work-chart svg")).to_be_visible(timeout=25000)
 except AssertionError:
  print("Chart state:",m.locator("#v2-work-chart").all_text_contents())
  print("Metrics state:",m.locator("#v2-private-metrics").all_text_contents())
  m.screenshot(path=str(OUT/"chart-failure.png"))
  raise
 expect(m.locator("#v2-work-chart")).to_contain_text("90.00 USD")
 expect(m.locator("#v2-work-watch")).to_contain_text("EURUSD")
 nav(o,"/dashboard")
 expect(o.locator("#v2-work-chart")).to_contain_text("No closed trades")
 expect(o.locator("#v2-work-watch")).to_contain_text("No instruments saved")
 nav(m,"/dashboard/article/pages-v2-isolated-story")
 expect(m.locator("[data-save-article]")).to_have_text("Save article",timeout=20000)
 m.locator("[data-save-article]").click()
 expect(m.locator("[data-save-article]")).to_have_text("Remove from saved")
 assert sql(f"select count(*) from saved_content where user_id='{uid}' and content_id='{aid}'")=="1"
 m.reload()
 expect(m.locator("[data-save-article]")).to_have_text("Remove from saved",timeout=20000)
 nav(o,"/dashboard/article/pages-v2-isolated-story")
 expect(o.locator("[data-save-article]")).to_have_text("Save article",timeout=20000)
 if not m.evaluate("Boolean(navigator.share)"):
  m.locator("[data-share-article]").click()
  m.wait_for_function("async()=> (await navigator.clipboard.readText()).endsWith('#/news/pages-v2-isolated-story')")
 nav(m,"/dashboard")
 expect(m.locator("#v2-work-saved")).to_contain_text("Isolated acceptance story")
 m.screenshot(path=str(OUT/"workspace-reference-1536x1024.png"))
 for w in [1024,1280,1366,1440,1536,1648,1920,320,360,390,430]:
  m.set_viewport_size({"width":w,"height":900 if w>=1024 else 844})
  assert m.evaluate("document.documentElement.scrollWidth")<=w+2,("workspace",w)
  m.screenshot(path=str(OUT/f"workspace-{w}.png"))
 m.set_viewport_size({"width":1440,"height":900})
 nav(m,"/dashboard/article/pages-v2-isolated-story")
 m.locator("[data-save-article]").click()
 expect(m.locator("[data-save-article]")).to_have_text("Save article")
 assert sql(f"select count(*) from saved_content where user_id='{uid}' and content_id='{aid}'")=="0"
 nav(m,"/admin")
 expect(m.locator("main")).to_contain_text("Access denied")
 sql("select public.bootstrap_super_admin('pages-other@test.local')")
 nav(o,"/admin")
 expect(o.locator(".ws-admin-tag")).to_be_visible(timeout=20000)
 records=[]
 for page,kind,home in [(m,"member","/dashboard"),(o,"admin","/admin")]:
  nav(page,home)
  links=page.locator(".ws-side a[href^='#/']").evaluate_all("els=>els.map(e=>e.getAttribute('href').slice(1)).filter(x=>x.startsWith('/"+("admin" if kind=="admin" else "dashboard")+"'))")
  for route in dict.fromkeys(links):
   nav(page,route);page.wait_for_timeout(500)
   title=page.locator("main").inner_text()[:300]
   filename=kind+"-"+str(len(records))+".png"
   page.screenshot(path=str(OUT/filename))
   records.append({"kind":kind,"route":route,"file":filename,"placeholder":"not connected" in title.lower(),"overflow":page.evaluate("document.documentElement.scrollWidth")>1442})
 (OUT/"route-inventory.json").write_text(json.dumps(records,indent=2))
 assert sql(f"select count(*) from saved_content where user_id='{oid}' and content_id='{aid}'")=="0"
 nav(m,"/logout")
 expect(m.locator("[data-auth-form]")).to_be_visible(timeout=20000)
 m.locator("[name=email]").fill("pages-member@test.local")
 m.locator("[name=password]").fill("PagesFixture123!")
 m.get_by_role("button",name="Login",exact=True).click()
 expect(m.locator(".v2-work-hero")).to_be_visible(timeout=25000)
 browser.close()
print("PASS: static isolated signup, login, persistence, owner-bound journal, watchlist, saved content, unsave, share fallback, admin refusal and admin fixture route inventory")
