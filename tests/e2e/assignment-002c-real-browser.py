"""Actual browser -> local Auth/PostgREST -> PostgreSQL; no mocked API responses."""
from playwright.sync_api import sync_playwright
from urllib.parse import urlsplit
import subprocess
BASE="http://localhost:3100/pages/"
def go(p,path,selector):
    p.goto(BASE+"#"+path,wait_until="domcontentloaded")
    p.locator(selector).first.wait_for(state="visible",timeout=20000)
def login(p,email,pw="IsolatedTest!12345"):
    go(p,"/login","[data-auth-form]")
    p.locator("[name=email]").fill(email)
    p.locator("[name=password]").fill(pw)
    p.locator("[data-auth-form] button").click()
    p.locator(".ws-member-enterprise").wait_for(timeout=20000)
def sql(q):
    return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
def pick(p,label):
    p.locator("[data-resource-row]").filter(has_text=label).first.click()
def check(msg):print("PASS browser "+msg,flush=True)
with sync_playwright() as pw:
    browser=pw.chromium.launch()
    for width in (390,1440):
        ctx=browser.new_context(viewport={"width":width,"height":900})
        # Fail closed against all production and external endpoints. No response interception.
        ctx.route("**/*",lambda route:route.continue_() if urlsplit(route.request.url).hostname in ("localhost","127.0.0.1") else route.abort())
        p=ctx.new_page();p.set_default_timeout(15000)
        p.on("dialog",lambda d:d.accept())
        login(p,"member-b@example.invalid")
        go(p,"/dashboard/profile","[data-profile]")
        name="Real Browser "+str(width)
        p.locator("[name=full_name]").fill(name);p.locator("[data-profile] button").click()
        p.locator("[data-message]").filter(has_text="Profile saved").wait_for()
        p.reload();p.wait_for_function("(name)=>document.querySelector('[data-profile] [name=full_name]')?.value===name",arg=name)
        assert sql("select full_name from public.profiles where email='member-b@example.invalid'")==name
        go(p,"/dashboard/watchlist","[data-personal-form]")
        p.locator("[name=symbol]").select_option("XAUUSD")
        p.locator("[data-personal-form] button").click()
        p.locator("[data-personal-list]").filter(has_text="XAUUSD").wait_for()
        p.reload();p.locator("[data-personal-list]").filter(has_text="XAUUSD").wait_for()
        assert sql("select count(*) from personal_watchlist w join profiles p on p.id=w.user_id where p.email='member-b@example.invalid' and symbol='XAUUSD'")=="1"
        go(p,"/admin/overview","h1:has-text('Access denied')")
        check(str(width)+" member profile/watchlist persistence and admin denial")
        go(p,"/logout","[data-auth-form]")
        login(p,"admin@example.invalid")
        go(p,"/admin/overview",".ws-admin-enterprise")
        if width==390:
            p.locator("[data-ws-menu]").click();assert p.locator("#ws-navigation").is_visible();p.keyboard.press("Escape")
        assert p.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1")
        check(str(width)+" authenticated admin shell and responsive navigation")
        for module,label,field,value,query in [
            ("brokers","QA edited","name","QA Browser "+str(width),"select name from brokers where slug='qa-real-broker'"),
            ("sources","QA Source","refresh_minutes",str(40+width//100),"select refresh_minutes from news_sources where name='QA Source'"),
            ("navigation","QA nav edited","label","QA Navigation "+str(width),"select label from navigation_items where id='20000000-0000-4000-8000-000000000004'"),
            ("footer","QA footer edited","title","QA Footer "+str(width),"select title from footer_sections where column_key='qa-col'"),
            ("ads","QA campaign","headline","QA Advert "+str(width),"select headline from advertisements where campaign_name='QA campaign'")]:
            go(p,"/admin/"+module,"[data-resource-row]")
            # Existing fixture records are retained across the two viewport runs.
            if width==1440:
                label={"brokers":"QA Browser 390","navigation":"QA Navigation 390","footer":"QA Footer 390"}.get(module,label)
            pick(p,label)
            p.locator("[data-admin-resource-form] [name="+field+"]").fill(value)
            p.locator("[data-admin-resource-form] button").click()
            p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
            p.reload();p.locator("[data-resource-row]").first.wait_for()
            assert sql(query)==value,(module,sql(query),value)
            check(str(width)+" "+module+" real browser mutation and database persistence")
        go(p,"/admin/audit","[data-resource-row]");assert p.locator("[data-resource-row]").count()>0
        go(p,"/admin/analytics","h2:has-text('Analytics · last 30 days')")
        check(str(width)+" audit and aggregate analytics real retrieval")
        ctx.close()
    browser.close()
print("PASS real desktop/mobile browser-to-backend acceptance subset",flush=True)
