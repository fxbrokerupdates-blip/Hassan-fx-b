"""Actual static admin account revocation and general setting editors against PG17."""
import json,subprocess
from playwright.sync_api import sync_playwright
from urllib.parse import urlsplit
BASE="http://localhost:3100/pages/"
def sql(q):return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
def go(p,path,sel):
 p.goto(BASE+"#"+path,wait_until="domcontentloaded");p.locator(sel).first.wait_for(timeout=20000)
def login(p,email):
 go(p,"/login","[data-auth-form]");p.fill("[name=email]",email);p.fill("[name=password]","IsolatedTest!12345");p.locator("[data-auth-form] button").click();p.locator(".ws-member-enterprise").wait_for()
def pick(p,label):p.locator("[data-resource-row]").filter(has_text=label).first.click()
def save(p,value):
 p.locator("[data-admin-resource-form] [name=value]").fill(json.dumps(value))
 p.locator("[data-admin-resource-form] button").click()
 p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
with sync_playwright() as pw:
 browser=pw.chromium.launch()
 for width in (390,1440):
  def context():
   c=browser.new_context(viewport={"width":width,"height":900})
   c.route("**/*",lambda r:r.continue_() if urlsplit(r.request.url).hostname in ("localhost","127.0.0.1") else r.abort())
   return c
  ctx=context();p=ctx.new_page();p.set_default_timeout(15000);p.on("dialog",lambda d:d.accept())
  target=context();tp=target.new_page();login(tp,"qa-lifecycle-target@example.invalid")
  login(p,"admin@example.invalid")
  go(p,"/admin/users","[data-resource-row]");pick(p,"qa-lifecycle-target")
  p.locator("[data-revoke-sessions]").click();p.locator("[data-message]").filter(has_text="All sessions revoked").wait_for()
  assert sql("select count(*) from auth.sessions s join auth.users u on u.id=s.user_id where u.email='qa-lifecycle-target@example.invalid'")=="0"
  tp.reload();tp.wait_for_function("!document.querySelector('[data-profile]') && (document.body.innerText.includes('Sign in') || document.body.innerText.includes('Login') || document.body.innerText.includes('Access denied') || document.body.innerText.includes('Account'))")
  target.close()
  print("PASS browser "+str(width)+" administrative all-device session revocation",flush=True)
  go(p,"/admin/settings","[data-resource-row]")
  for key,field,value in [("site.general","tagline","QA browser "+str(width)),("site.theme","primary_gold","#234567"),("site.seo","default_title","QA title "+str(width)),("site.footer","description","QA footer "+str(width)),("site.legal","about","QA legal "+str(width)),("content.access","guest_preview",False)]:
   pick(p,key);old=json.loads(p.locator("[data-admin-resource-form] [name=value]").input_value());v=dict(old);v[field]=not old[field] if key=="content.access" else value
   save(p,v);p.reload();pick(p,key)
   assert json.loads(p.locator("[data-admin-resource-form] [name=value]").input_value())==v
   save(p,old);p.reload();pick(p,key)
   assert json.loads(p.locator("[data-admin-resource-form] [name=value]").input_value())==old
  print("PASS browser "+str(width)+" all six additional general setting editors persisted and restored",flush=True)
  ctx.close()
 browser.close()
