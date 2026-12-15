"""Real admin -> CMS -> public navigation/footer acceptance, after isolated catalog activation."""
from playwright.sync_api import sync_playwright
from urllib.parse import urlsplit
import subprocess
BASE="http://localhost:3100/pages/"
def sql(q):
    return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
def go(p,path,selector):
    p.goto(BASE+"#"+path,wait_until="domcontentloaded")
    p.locator(selector).first.wait_for(state="visible",timeout=20000)
def save(p,field,value):
    el=p.locator("[data-admin-resource-form] [name="+field+"]")
    if isinstance(value,bool):el.set_checked(value)
    else:el.fill(value)
    p.locator("[data-admin-resource-form] button").click()
    p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
def pick(p,label):p.locator("[data-resource-row]").filter(has_text=label).first.click()
assert sql("select count(*) from navigation_items where id::text like 'f2002c00-0000-4000-8000-%' and parent_id is null")=="7"
assert sql("select count(*) from navigation_items where id::text like 'f2002c00-0000-4000-8000-%' and parent_id is not null")=="33"
with sync_playwright() as pw:
    browser=pw.chromium.launch()
    for width in (390,1440):
        ctx=browser.new_context(viewport={"width":width,"height":900})
        ctx.route("**/*",lambda r:r.continue_() if urlsplit(r.request.url).hostname in ("localhost","127.0.0.1") else r.abort())
        p=ctx.new_page();p.set_default_timeout(15000)
        go(p,"/login","[data-auth-form]")
        p.fill("[name=email]","admin@example.invalid");p.fill("[name=password]","IsolatedTest!12345")
        p.locator("[data-auth-form] button").click();p.locator(".ws-member-enterprise").wait_for()
        go(p,"/admin/navigation","[data-resource-row]")
        assert p.locator("[data-resource-row]").count()==40
        pick(p,"Economic Calendar");save(p,"label","Calendar QA "+str(width))
        go(p,"/",".hp-footer")
        p.reload();p.wait_for_function("(v)=>document.querySelector('#nav [data-nav-key=calendar] .fx-nav-primary')?.textContent.trim()===v",arg="Calendar QA "+str(width))
        assert p.locator("#nav .fx-nav-primary").count()==7
        go(p,"/admin/navigation","[data-resource-row]")
        pick(p,"Broker Comparison");save(p,"is_visible",False)
        go(p,"/",".hp-footer");p.reload();p.wait_for_function("(v)=>document.querySelector('#nav [data-nav-key=calendar] .fx-nav-primary')?.textContent.trim()===v",arg="Calendar QA "+str(width))
        assert p.locator("#nav [data-nav-key=brokers] a").filter(has_text="Broker Comparison").count()==0
        go(p,"/admin/navigation","[data-resource-row]");pick(p,"Broker Comparison");save(p,"is_visible",True)
        pick(p,"Calendar QA "+str(width));save(p,"label","Economic Calendar")
        go(p,"/admin/footer","[data-resource-row]");pick(p,"Broker Research");save(p,"title","QA Footer Catalog "+str(width))
        go(p,"/",".hp-footer");p.reload();p.locator(".hp-footer h3").filter(has_text="QA Footer Catalog "+str(width)).wait_for()
        go(p,"/admin/footer","[data-resource-row]");pick(p,"QA Footer Catalog "+str(width));save(p,"title","Broker Research")
        assert sql("select count(*) from navigation_items where id='20000000-0000-4000-8000-000000000004'")=="1"
        assert sql("select count(*) from footer_sections where column_key='qa-col'")=="1"
        print("PASS browser "+str(width)+" managed public navigation and footer edits, visibility, restore and legacy preservation",flush=True)
        ctx.close()
    browser.close()
print("PASS approved catalog real persistence and public rendering",flush=True)
