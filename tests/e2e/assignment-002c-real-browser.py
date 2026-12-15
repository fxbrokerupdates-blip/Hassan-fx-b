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
        go(p,"/dashboard/brokers","[data-follow]")
        fav=p.locator("[data-favourites] article").filter(has_text="QA Active Browser Broker").locator("[data-follow]")
        fav.click();p.wait_for_function("document.querySelector('[data-follow=\"20000000-0000-4000-8000-000000000009\"]')?.getAttribute('aria-pressed')==='true'")
        p.reload();p.locator('[data-follow="20000000-0000-4000-8000-000000000009"][aria-pressed=true]').wait_for()
        p.locator('[data-follow="20000000-0000-4000-8000-000000000009"]').click()
        p.locator('[data-follow="20000000-0000-4000-8000-000000000009"][aria-pressed=false]').wait_for()
        check(str(width)+" favourite broker follow/unfollow persistence")
        go(p,"/dashboard/article/qa-real-article","[data-save-article]")
        p.locator("[data-save-article]").click();p.locator("[data-save-article]").filter(has_text="Saved").wait_for()
        go(p,"/dashboard/saved","[data-personal-list] a[href='#/dashboard/article/qa-real-article']")
        check(str(width)+" saved article real retrieval")
        go(p,"/dashboard/journal","[data-journal]")
        p.fill("[name=symbol]","XAUUSD");p.fill("[name=entry]","2000");p.fill("[name=lots]","0.1");p.fill("[name=notes]","Browser trade "+str(width))
        p.locator("[data-journal] button.btn.gold").click();p.locator("[data-personal-status]").filter(has_text="Trade saved").wait_for()
        p.reload();p.locator("[data-personal-list]").filter(has_text="XAUUSD").wait_for()
        assert sql("select count(*) from personal_trade_journal j join profiles p on p.id=j.user_id where p.email='member-b@example.invalid' and notes='Browser trade "+str(width)+"'")=="1"
        check(str(width)+" journal real persistence")
        go(p,"/dashboard/plan","[data-plan]")
        p.fill("[name=balance]","1000");p.fill("[name=risk]","1");p.fill("[name=plan]","Browser plan "+str(width))
        p.locator("[data-plan] button").click();p.locator("[data-personal-status]").filter(has_text="Trading plan saved").wait_for()
        p.reload();p.wait_for_function("(v)=>document.querySelector('[name=plan]')?.value===v",arg="Browser plan "+str(width))
        check(str(width)+" trading plan persistence")
        go(p,"/dashboard/alerts","[data-alert]")
        p.fill("[name=threshold]",str(1+width/10000))
        p.locator("[data-alert] button").click();p.locator("[data-personal-status]").filter(has_text="Rule saved").wait_for()
        p.reload();p.locator("[data-personal-list]").filter(has_text="EURUSD").wait_for()
        assert sql("select count(*) from personal_alert_rules r join profiles p on p.id=r.user_id where p.email='member-b@example.invalid' and threshold="+str(1+width/10000))=="1"
        check(str(width)+" reference-rate alert rule persistence")
        sql("with n as (insert into public.notifications(title,category) values ('QA notice "+str(width)+"','account') returning id) insert into public.user_notifications(notification_id,user_id) select n.id,p.id from n,profiles p where p.email='member-b@example.invalid'")
        go(p,"/dashboard/notifications","[data-read]")
        n=p.locator("[data-personal-list] article").filter(has_text="QA notice "+str(width))
        n.locator("[data-read]").click();n.locator("[data-read]").wait_for(state="detached")
        p.reload();p.locator("[data-personal-list] article").filter(has_text="QA notice "+str(width)).filter(has_text="Read").wait_for()
        assert sql("select count(*) from user_notifications u join notifications n on n.id=u.notification_id where n.title='QA notice "+str(width)+"' and read_at is not null")=="1"
        check(str(width)+" notification read state persists")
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
        go(p,"/admin/settings","[data-resource-row]");pick(p,"site.maintenance")
        import json
        v={"enabled":False,"message":"Browser maintenance "+str(width)}
        p.locator("[data-admin-resource-form] [name=value]").fill(json.dumps(v))
        p.locator("[data-admin-resource-form] button").click()
        p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
        p.reload();pick(p,"site.maintenance")
        assert json.loads(p.locator("[data-admin-resource-form] [name=value]").input_value())==v
        check(str(width)+" website settings persisted")
        go(p,"/admin/users","[data-resource-row]");pick(p,name)
        p.locator("[data-admin-resource-form] [name=status]").select_option("suspended")
        p.locator("[data-admin-resource-form] button").click()
        p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
        assert sql("select status from profiles where email='member-b@example.invalid'")=="suspended"
        pick(p,name);p.locator("[data-admin-resource-form] [name=status]").select_option("active")
        p.locator("[data-admin-resource-form] button").click()
        p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
        assert sql("select status from profiles where email='member-b@example.invalid'")=="active"
        check(str(width)+" user status mutations persisted")
        approved_slug="avatrade" if width==390 else "axi"
        approved_name="QA Approved "+str(width)
        sql("insert into brokers(slug,name,status,last_verified_at) values ('"+approved_slug+"','"+approved_name+"','archived',now())")
        go(p,"/admin/brokers","[data-resource-row]");pick(p,approved_name)
        p.locator("[data-admin-resource-form] [name=status]").select_option("active")
        p.locator("[data-admin-resource-form] button").click()
        p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
        assert sql("select status from brokers where slug='"+approved_slug+"'")=="active"
        pick(p,approved_name);p.locator("[data-admin-resource-form] [name=status]").select_option("archived")
        p.locator("[data-admin-resource-form] button").click()
        p.locator("[data-message]").filter(has_text="Changes saved successfully").wait_for()
        assert sql("select status from brokers where slug='"+approved_slug+"'")=="archived"
        check(str(width)+" approved broker publication and archive persisted")
        go(p,"/admin/news?status=pending_review","[data-editor]")
        title="QA Browser editorial "+str(width)
        p.fill("[data-editor] [name=title]",title);p.fill("[data-editor] [name=summary]","QA editorial summary");p.fill("[data-editor] [name=content]","QA original article")
        p.locator("[data-editor] [name=status]").select_option("pending_review")
        p.locator("[data-editor] [type=submit]").click();p.locator("[data-message]").filter(has_text="Saved successfully").wait_for()
        p.locator("[data-edit]").filter(has_text=title).click()
        p.locator("[data-editor] [name=status]").select_option("published")
        p.locator("[data-editor] [type=submit]").click();p.locator("[data-message]").filter(has_text="Saved successfully").wait_for()
        assert sql("select status from news_articles where title='"+title+"'")=="published"
        check(str(width)+" article review and publication persisted")
        go(p,"/admin/intelligence","[data-resource-row]");pick(p,"QA intelligence provider")
        assert "last success" in p.locator("[data-resource-detail]").inner_text()
        check(str(width)+" economic source health real database retrieval")
        go(p,"/admin/calendar","[data-calendar-health]")
        p.locator("[data-calendar-health]").filter(has_text="Calendar health unavailable").wait_for()
        check(str(width)+" calendar external dependency fails closed when egress blocked")
        go(p,"/admin/audit","[data-resource-row]");assert p.locator("[data-resource-row]").count()>0
        go(p,"/admin/analytics","h2:has-text('Analytics · last 30 days')")
        check(str(width)+" audit and aggregate analytics real retrieval")
        ctx.close()
    browser.close()
print("PASS real desktop/mobile browser-to-backend acceptance subset",flush=True)
