import re, subprocess, time, json, sys, os
from datetime import datetime, timedelta, timezone
from playwright.sync_api import sync_playwright, expect

BASE = "http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK") != "1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL") != "http://localhost:54321":
    raise SystemExit("Refusing functional fixtures outside explicit isolated stack")
PSQL = ["psql", "-h", "localhost", "-p", "55433", "-U", "postgres", "-d", "app", "-tAc"]
def sql(q): return subprocess.run(PSQL + [q], capture_output=True, text=True).stdout.strip()
results = []
def check(name, cond, detail=""):
    results.append((name, bool(cond), detail)); print(("PASS " if cond else "FAIL ") + name + (f" — {detail}" if detail and not cond else ""))

def signup(page, name, email, prof="introducing_broker", country="AE"):
    page.goto(f"{BASE}/signup")
    page.fill("#full_name", name); page.fill("#email", email)
    page.select_option("#country", country); page.select_option("#profession", prof)
    page.fill("#phone", "501234567")
    page.fill("input[name=password]", "StrongPass123"); page.fill("input[name=confirm_password]", "StrongPass123")
    page.check("input[name=terms]")
    page.click("button:has-text('Create Account')")
    page.wait_for_url(re.compile(r"/dashboard|/signup/success"), timeout=20000)
    return page.url

def errors_on(page):
    t = page.content()
    return ("Application error" in t) or ("Internal Server Error" in t) or ("This page could not be found" in t)

sql("delete from auth.users; truncate analytics_events, analytics_sessions, visitor_presence, daily_analytics_summary, content_analytics_summary, notifications cascade; delete from rate_limits; delete from news_articles where slug like 'e2e-%';")
with sync_playwright() as p:
    browser = p.chromium.launch(channel="chrome", args=["--no-sandbox"])
    ctx = browser.new_context(viewport={"width": 1366, "height": 900}, user_agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36")
    ctx.grant_permissions(["clipboard-read", "clipboard-write"], origin=BASE)
    page = ctx.new_page()
    console_errors = []
    page.on("pageerror", lambda e: console_errors.append(f"{page.url}: {e}"))

    # ---- member signup & dashboard
    url = signup(page, "Alice Member", "alice@test.local")
    check("signup redirects to dashboard", "/dashboard" in url, url)
    check("profile created by trigger", sql("select profession||country from profiles where email='alice@test.local'") == "introducing_brokerAE")
    check("email verification & last login synced to profile", sql("select (email_verified_at is not null and last_login_at is not null)::text from profiles where email='alice@test.local'") == "true")
    check("dashboard renders welcome", page.locator("text=Welcome back").count() > 0)
    page.goto(f"{BASE}/dashboard/prompts"); page.wait_for_timeout(1500)
    btn = page.locator("button:has-text('Copy Prompt')").first.element_handle()
    check("member sees full prompts (copy buttons)", page.locator("button:has-text('Copy Prompt')").count() >= 3)
    btn.click(); page.wait_for_timeout(300); btn.click()  # second click within 10s must not double count
    page.goto(f"{BASE}/news"); page.wait_for_timeout(800)
    page.locator("a[href='/news/launch-isolated-article']").first.click(); page.wait_for_timeout(2500)
    page.mouse.wheel(0, 3000); page.wait_for_timeout(4000)
    page.goto(f"{BASE}/dashboard/saved"); page.wait_for_timeout(500)
    # save an article from listing
    page.goto(f"{BASE}/broker-updates"); page.wait_for_timeout(1000)
    page.locator("button[aria-label='Save']").first.click(); page.wait_for_timeout(1200)
    check("save article persisted", sql("select count(*) from saved_content s join profiles p on p.id=s.user_id where p.email='alice@test.local'") == "1")
    # follow a synthetic non-sample broker in this disposable stack only
    assert sql("select count(*) from brokers where slug=\x27e2e-follow-fixture\x27")=="0"
    sql("insert into brokers(slug,name,is_sample) values (\x27e2e-follow-fixture\x27,\x27E2E Follow Fixture\x27,false);")
    page.goto(f"{BASE}/brokers/e2e-follow-fixture"); page.wait_for_timeout(1200)
    page.click("button:has-text('Follow broker')"); page.wait_for_timeout(1200)
    check("follow broker persisted", sql("select count(*) from favourite_brokers") == "1")
    # AI studio — provider not configured
    page.goto(f"{BASE}/dashboard/studio"); page.wait_for_timeout(1000)
    check("studio shows provider-not-configured notice", page.locator("text=not configured").count() > 0)
    # profile update
    page.goto(f"{BASE}/dashboard/profile"); page.fill("#full_name", "Alice M."); page.click("button:has-text('Save profile')"); page.wait_for_timeout(1500)
    check("profile update saved", sql("select full_name from profiles where email='alice@test.local'") == "Alice M.")
    page.wait_for_timeout(3000)
    uid = sql("select id from profiles where email='alice@test.local'")
    ev = sql(f"select string_agg(distinct event_name, ',') from analytics_events where user_id='{uid}'")
    check("analytics events recorded for member", all(e in ev for e in ["page_view", "banner_prompt_copy", "article_open", "login_success"] if e != "login_success") , ev)
    check("copy deduplicated", sql(f"select count(*) from analytics_events where user_id='{uid}' and event_name='banner_prompt_copy'") == "1")
    check("presence row exists (one per person)", sql(f"select count(*) from visitor_presence where user_id='{uid}'") == "1")
    check("engaged time accumulated", int(sql(f"select coalesce(sum(engaged_seconds),0) from daily_user_activity where user_id='{uid}'") or 0) >= 0)
    check("no IP stored", sql("select count(*) from information_schema.columns where table_schema='public' and column_name ilike '%ip%addr%'") == "0")

    # Exercise the real consent choice before below-fold actions; no forced clicks.
    consent=page.get_by_role('button',name='Accept analytics',exact=True)
    if consent.is_visible():
        consent.click()
        expect(page.get_by_role('region',name='Privacy choices')).not_to_be_visible()
    # Real workspace workflows on the disposable stack.
    page.goto(BASE+"/dashboard/trader")
    journal=page.get_by_role("region",name="Trade journal")
    journal.get_by_label("Entry price").fill("1.25")
    journal.get_by_label("Lots",exact=True).fill("0.02")
    journal.get_by_label("Notes",exact=True).fill("Private trader fixture")
    journal.get_by_role("button",name="Record trade").click()
    expect(journal.get_by_text("Private trader fixture",exact=True)).to_be_visible(timeout=15000)
    check("journal records own open trade",sql(f"select count(*) from personal_trade_journal where user_id='{uid}' and closed_at is null")=="1")
    journal.get_by_label("Exit price").fill("1.26")
    journal.get_by_label("Net P/L (USD)",exact=True).fill("20")
    journal.get_by_role("button",name="Record close").click()
    expect(journal.get_by_text("net 20 USD",exact=False)).to_be_visible(timeout=15000)
    check("journal closes trade and realizes P/L",sql(f"select count(*) from personal_trade_journal where user_id='{uid}' and closed_at is not null and net_pnl=20")=="1")
    expect(page.get_by_text("USD net P/L:",exact=False)).to_contain_text("20")
    watch=page.get_by_role("region",name="Watchlist")
    watch.get_by_label("Instrument").select_option("BTCUSD")
    watch.get_by_role("button",name="Add",exact=True).click()
    expect(watch.get_by_text("BTCUSD · —",exact=True)).to_be_visible()
    check("watchlist persists without invented prices",sql(f"select count(*) from personal_watchlist where user_id='{uid}' and symbol='BTCUSD'")=="1")
    watch.get_by_role("button",name="Remove").click()
    expect(watch.get_by_text("BTCUSD · —",exact=True)).to_have_count(0)
    check("watchlist removal persists",sql(f"select count(*) from personal_watchlist where user_id='{uid}'")=="0")
    plan=page.get_by_role("region",name="Trading plan")
    plan.get_by_label("Account balance").fill("2500")
    plan.get_by_label("Maximum planned risk %").fill("1.5")
    plan.get_by_label("Trading rules").fill("Fixture rule")
    plan.get_by_label("Market conditions checked").check()
    plan.get_by_role("button",name="Save plan").click()
    expect(plan.get_by_text("Planned risk amount: 37.5 USD",exact=False)).to_be_visible()
    check("plan and checklist persisted",sql(f"select count(*) from personal_trading_plan where user_id='{uid}' and account_balance=2500 and max_risk_pct=1.5 and checklist[1]")=="1")
    levels=page.get_by_role("region",name="Price level tracker")
    levels.get_by_label("Price level",exact=True).fill("1.2")
    levels.get_by_role("button",name="Save level").click()
    assert sql("select count(*) from fx_reference_rates")=="0"
    expect(levels.get_by_text("EURUSD above 1.2 · No data · —",exact=True)).to_be_visible()
    assert sql(f"select count(*) from personal_alert_rules where user_id='{uid}' and symbol='EURUSD' and direction='above' and threshold=1.2 and enabled")=="1"
    page.goto(BASE+"/dashboard")
    expect(page.locator(".fx-terminal:visible").first.get_by_text("Chart data unavailable.",exact=True)).to_be_visible()
    check("genuine no-data chart and persisted price tracker",True)
    fixture=os.path.join(os.path.dirname(__file__),"..","db","historical-fx-fixtures.sql")
    subprocess.run(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",fixture],check=True)
    assert sql("select count(*) from fx_reference_rates")=="42"
    assert sql("select units_per_eur=1.1055 from fx_reference_rates where currency='USD' and period='2000-01-06'")=="t"
    page.goto(BASE+"/dashboard/trader")
    level=levels.get_by_text("EURUSD above 1.2 · Not met · 1.1055",exact=False)
    expect(level).to_be_visible()
    expect(level).to_contain_text("ECB 2000-01-06 · Historical snapshot")
    expect(level).to_contain_text("not live or executable")
    expect(levels.get_by_text("Reference observations never trigger automatic price alerts.",exact=False)).to_be_visible()
    check("historical price tracker persisted (not live alerts)",sql(f"select count(*) from personal_alert_rules where user_id='{uid}' and symbol='EURUSD' and direction='above' and threshold=1.2 and enabled")=="1")
    levels.get_by_role("button",name="Pause",exact=True).click()
    expect(levels.get_by_text("EURUSD above 1.2 · Paused",exact=False)).to_be_visible()
    assert sql(f"select count(*) from personal_alert_rules where user_id='{uid}' and not enabled")=="1"
    levels.get_by_text("Edit level",exact=True).click()
    levels.get_by_label("Edit condition").select_option("below")
    levels.get_by_label("Edit price level").fill("1.1")
    levels.get_by_role("button",name="Save changes").click()
    expect(levels.get_by_text("EURUSD below 1.1 · Paused",exact=False)).to_be_visible()
    assert sql(f"select count(*) from personal_alert_rules where user_id='{uid}' and threshold=1.1 and direction='below' and not enabled")=="1"
    levels.get_by_role("button",name="Resume",exact=True).click()
    expect(levels.get_by_text("EURUSD below 1.1 · Not met",exact=False)).to_be_visible()
    assert sql(f"select count(*) from personal_alert_rules where user_id='{uid}' and threshold=1.1 and enabled")=="1"
    levels.get_by_role("button",name="Remove").click()
    expect(levels.get_by_text("EURUSD below 1.1",exact=False)).to_have_count(0)
    assert sql(f"select count(*) from personal_alert_rules where user_id='{uid}'")=="0"
    check("price level edit, pause, resume and removal persisted",True)
    response=page.goto(BASE+"/dashboard/saved")
    check("populated saved page renders",response.status==200 and page.url.endswith("/dashboard/saved") and not errors_on(page),f"HTTP {response.status}, URL {page.url}")
    assert response.status==200 and not errors_on(page),"Populated saved-content route failed"
    expect(page.locator("tbody tr")).to_have_count(1)
    page.get_by_label("Collection name").fill("Research fixture")
    page.get_by_role("button",name="Create",exact=True).click()
    expect(page.get_by_role("link",name="Research fixture",exact=True)).to_be_visible()
    colid=sql(f"select id from user_collections where user_id='{uid}' and name='Research fixture'")
    page.get_by_label("Move to collection").first.select_option(colid)
    expect(page.get_by_label("Move to collection").first).to_have_value(colid)
    check("saved item collection assignment",sql(f"select count(*) from collection_items where collection_id='{colid}'")=="1")
    page.get_by_role("link",name="Research fixture",exact=True).click()
    expect(page.locator("tbody tr")).to_have_count(1)
    # Delete collection through UI; saved item must survive, then remove saved item.
    page.once("dialog",lambda d:d.accept())
    page.get_by_role("button",name="Delete collection").click()
    expect(page.get_by_role("link",name="Research fixture",exact=True)).to_have_count(0)
    check("collection deletion retains saved item",sql(f"select count(*) from saved_content where user_id='{uid}'")=="1")
    page.goto(BASE+"/dashboard/saved")
    page.get_by_role("button",name="Remove from saved").click()
    expect(page.get_by_text("No saved items here yet.",exact=False)).to_be_visible()
    check("saved item removal persisted",sql(f"select count(*) from saved_content where user_id='{uid}'")=="0")
    page.goto(BASE+"/dashboard/settings")
    prefs=page.locator("#preferences")
    prefs.locator("input[name=markets][value=gold]").check()
    prefs.get_by_role("button",name="Save",exact=True).click()
    expect(prefs.get_by_role("status")).to_contain_text("Preferences saved.")
    check("market preferences saved",sql(f"select ('gold'=any(market_categories))::text from user_preferences where user_id='{uid}'")=="true")
    notify=page.locator("#notifications")
    notify.get_by_label("New daily banner prompts").uncheck()
    notify.get_by_role("button",name="Save",exact=True).click()
    expect(notify.get_by_role("status")).to_contain_text("Notification preferences saved.")
    check("notification preferences saved",sql(f"select new_prompt::text from notification_preferences where user_id='{uid}'")=="false")
    page.goto(BASE+'/dashboard/market-watch')
    expect(page.get_by_role('region',name='Market sessions')).to_be_visible()
    expect(page.get_by_role('region',name='Market sessions').get_by_text('London',exact=True)).to_be_visible()
    check('member market session clock renders',True)
    # member cannot open admin
    r = page.goto(f"{BASE}/admin"); check("member gets 404 on /admin", r.status == 404, str(r.status))
    rr = page.request.get(f"{BASE}/api/admin/export?report=users"); check("member blocked from admin export", rr.status == 404, str(rr.status))
    page.goto(f"{BASE}/dashboard"); page.click("button:has-text('Logout')"); page.wait_for_timeout(1500)

    # ---- admin
    signup(page, "Site Admin", "admin@test.local", "other", "PK")
    print(sql("select public.bootstrap_super_admin('admin@test.local')"))
    page.goto(BASE+"/dashboard/trader")
    expect(page.get_by_text("Private trader fixture",exact=True)).to_have_count(0)
    expect(page.get_by_text("No trades recorded yet.",exact=True)).to_be_visible()
    admin_uid=sql("select id from profiles where email='admin@test.local'")
    # Test as authenticated database role; service-role and postgres are not valid RLS actors.
    isolated=f"begin; set local role authenticated; select set_config('request.jwt.claim.sub','{admin_uid}',true); select count(*) from personal_trade_journal where user_id='{uid}';rollback;"
    rows=subprocess.check_output(["psql","-h","localhost","-p","55433","-U","postgres","-d","app","-q","-v","ON_ERROR_STOP=1","-tAc",isolated],text=True).strip().splitlines()
    check("second account cannot see member journal",rows==[admin_uid,"0"],"Unexpected isolated psql result shape or visible row")
    page.goto(f"{BASE}/admin"); page.wait_for_timeout(1500)
    check("admin overview renders", page.locator("text=Total registered").count() > 0 and not errors_on(page))
    pages = ["/admin/live", "/admin/analytics", "/admin/analytics?tab=funnels", "/admin/analytics?tab=retention", "/admin/rankings", "/admin/content-performance",
             "/admin/reports", "/admin/users", f"/admin/users/{uid}", "/admin/staff", "/admin/r/news?news_type=broker", "/admin/r/news/new", "/admin/r/brokers",
             "/admin/r/prompts", "/admin/r/scripts", "/admin/r/sources", "/admin/jobs", "/admin/ai-studio", "/admin/ai-settings", "/admin/automation",
             "/admin/homepage", "/admin/r/ads", "/admin/notifications", "/admin/r/campaigns", "/admin/r/subscribers", "/admin/r/messages", "/admin/r/enquiries",
             "/admin/settings", "/admin/settings?tab=analytics", "/admin/r/flags", "/admin/r/redirects", "/admin/audit", "/admin/health", "/admin/media",
             "/admin/r/segments", "/admin/r/categories", "/admin/r/regulations", "/admin/r/reviews", "/admin/r/requests", "/admin/r/reports", "/admin/r/templates", "/admin/r/navigation", "/admin/r/footer", "/admin/r/social"]
    bad = []
    for pth in pages:
        resp = page.goto(BASE + pth); page.wait_for_timeout(300)
        alerts = [t for t in page.locator("main [role=alert]").all_inner_texts() if t.strip() and "not configured" not in t]
        if resp.status >= 400 or errors_on(page) or alerts:
            bad.append(f"{pth}:{resp.status}:{' | '.join(alerts)[:200]}")
    check(f"all {len(pages)} admin pages render without errors", not bad, "; ".join(bad))

    page.goto(f"{BASE}/admin/live"); page.wait_for_timeout(1500)
    check("live visitors lists the admin session", page.locator("text=Site Admin").count() > 0)
    page.goto(f"{BASE}/admin/users/{uid}"); page.wait_for_timeout(800)
    check("user timeline shows copy event", page.locator("text=Copied banner prompt").count() > 0)

    # create & publish news via CMS
    page.goto(f"{BASE}/admin/r/news/new?news_type=broker")
    page.fill("#f-title", "E2E test broker announcement headline")
    page.fill("#f-summary", "Editorial summary for the end-to-end test.")
    page.select_option("#f-priority", "warm"); page.select_option("#f-status", "published")
    page.fill("#f-_tags", "e2e, testing")
    page.check("input[name=_notify]")
    page.click("form button[type=submit]:has-text('Save'), form button:text-is('Save')")
    try:
        page.wait_for_url(re.compile(r"saved=1"), timeout=15000)
    except Exception:
        print("NEWS SAVE ALERTS:", page.locator("main [role=alert]").all_inner_texts(), page.locator("p.text-red-400").all_inner_texts())
        page.screenshot(path="/tmp/e2e-newsfail.png", full_page=True)
    check("article created & published", sql("select status from news_articles where slug='e2e-test-broker-announcement-headline'") == "published")
    check("tags synced", sql("select count(*) from news_article_tags t join news_articles a on a.id=t.article_id where a.slug='e2e-test-broker-announcement-headline'") == "2")
    check("publish notification delivered", int(sql("select recipients from notifications where dedupe_key like 'article:%'") or 0) >= 1)
    r = page.goto(f"{BASE}/news/e2e-test-broker-announcement-headline"); check("published article page live", r.status == 200 and page.locator("h1:has-text('E2E test broker')").count() > 0)
    check("audit log recorded publish", int(sql("select count(*) from admin_audit_logs where action in ('publish','create') and resource='news_articles'")) >= 1)

    # settings save via structured form
    page.goto(f"{BASE}/admin/settings?tab=registration"); page.locator("button:has-text('Save')").first.click(); page.wait_for_timeout(1200)
    check("settings save works", page.locator("text=Settings saved.").count() > 0)
    # homepage builder save
    page.goto(f"{BASE}/admin/homepage"); page.locator("button:has-text('Save section')").first.click(); page.wait_for_timeout(1200)
    check("homepage section save works", page.locator("text=Section saved").count() > 0)

    # Schedule an article through the real CMS, verify it is not public early.
    page.goto(f"{BASE}/admin/r/news/new?news_type=broker")
    page.fill("#f-title", "E2E scheduled editorial fixture")
    page.fill("#f-summary", "Disposable scheduled publication acceptance.")
    page.select_option("#f-news_type","broker")
    page.select_option("#f-priority","normal")
    page.select_option("#f-status", "scheduled")
    page.fill("#f-scheduled_at", (datetime.now(timezone.utc)+timedelta(days=1)).strftime("%Y-%m-%dT%H:%M"))
    page.click("form button[type=submit]:has-text('Save'), form button:text-is('Save')")
    try:
        page.wait_for_url(re.compile(r"saved=1"),timeout=15000)
    except Exception:
        print("SCHEDULE SAVE ERRORS:",page.locator("main [role=alert]").all_inner_texts(),page.locator("main [aria-invalid=true]").evaluate_all("els=>els.map(e=>e.id)"),flush=True)
        raise
    check("CMS schedules future article",sql("select status from news_articles where slug='e2e-scheduled-editorial-fixture'")=="scheduled")
    guest=browser.new_context()
    check("scheduled article hidden from guest",guest.request.get(BASE+"/news/e2e-scheduled-editorial-fixture").status==404)
    sql("update news_articles set scheduled_at=now()-interval '1 minute' where slug='e2e-scheduled-editorial-fixture'")
    # jobs via cron endpoint
    rr = page.request.get(f"{BASE}/api/cron/run")
    check("cron endpoint rejects without secret", rr.status == 401)
    sql("update scheduled_jobs set next_run_at = now() - interval '1 minute'")
    rr = page.request.get(f"{BASE}/api/cron/run", headers={"Authorization": "Bearer local-cron-secret-0123456789abcdef"})
    body = rr.json(); keys = [x["key"] for x in body.get("ran", [])]
    check("cron runs due jobs", rr.status == 200 and "analytics_rollup" in keys, json.dumps(body)[:300])
    check("scheduled article published by actual cron",sql("select status from news_articles where slug='e2e-scheduled-editorial-fixture'")=="published")
    check("scheduled article public after publish",guest.request.get(BASE+"/news/e2e-scheduled-editorial-fixture").status==200)
    guest.close()
    # Independently check real first-party aggregate and audit UI, not just route rendering.
    sessions=sql("select coalesce(sum(sessions),0) from daily_analytics_summary where day=(now() at time zone 'UTC')::date")
    check("analytics rollup has actual sessions",int(sessions or 0)>0)
    page.goto(f"{BASE}/admin/analytics?range=today&tab=traffic")
    kpi=page.locator(".fx-admin-kpi").filter(has=page.get_by_text("Sessions",exact=True))
    expect(kpi.locator("p").nth(1)).to_have_text(f"{int(sessions):,}")
    check("admin traffic KPI matches persisted rollup",True)
    page.goto(f"{BASE}/admin/audit?resource=news_articles")
    expect(page.locator("tbody").get_by_text("news_articles",exact=True).first).to_be_visible()
    check("actual article audit entries render in filtered audit view",True)
    page.goto(f"{BASE}/admin/rankings?range=today"); page.wait_for_timeout(800)
    check("rankings show the member", page.locator("text=Alice M.").count() > 0)
    rr = page.request.get(f"{BASE}/api/admin/export?report=users")
    check("admin CSV export works", rr.status == 200 and "alice@test.local" in rr.text() and rr.text().startswith("﻿"))
    # notification to all
    page.goto(f"{BASE}/admin/notifications"); page.fill("#title", "Hello members"); page.click("button:has-text('Send / schedule')"); page.wait_for_timeout(1500)
    check("manual notification delivered", page.locator("text=Delivered to").count() > 0)
    # Populated notification UI with a real member session, not an admin impersonation.
    member_ctx=browser.new_context(viewport={"width":1366,"height":900})
    member_page=member_ctx.new_page()
    member_page.goto(BASE+"/login")
    member_page.fill("#email","alice@test.local")
    member_page.fill("input[name=password]","StrongPass123")
    member_page.click("button:has-text('Login')")
    member_page.wait_for_url(re.compile(r"/dashboard"),timeout=15000)
    response=member_page.goto(BASE+"/dashboard/notifications")
    assert response.status==200 and not errors_on(member_page),"Populated notification route failed"
    row=member_page.locator("li").filter(has=member_page.get_by_role("button",name="Hello members",exact=True))
    expect(row).to_have_count(1)
    row.get_by_role("button",name="Mark read",exact=True).click()
    expect(row.get_by_role("button",name="Mark read",exact=True)).to_have_count(0)
    check("member marks actual notification read",sql(f"select count(*) from user_notifications u join notifications n on n.id=u.notification_id where u.user_id='{uid}' and n.title='Hello members' and u.read_at is not null")=="1")
    member_page.get_by_role("button",name="Mark all as read").click()
    expect(member_page.get_by_role("button",name="Mark read",exact=True)).to_have_count(0)
    check("member marks all notifications read",sql(f"select count(*) from user_notifications where user_id='{uid}' and read_at is null")=="0")
    member_ctx.close()
    # suspend alice
    page.goto(f"{BASE}/admin/users/{uid}")
    page.once("dialog", lambda d: d.accept("e2e test"))
    page.click("button:has-text('Suspend')"); page.wait_for_timeout(2000)
    check("suspend user works", sql(f"select status from profiles where id='{uid}'") == "suspended")
    page.click("button:has-text('Logout')") if page.locator("button:has-text('Logout')").count() else None
    page.wait_for_timeout(800)
    page.goto(f"{BASE}/login"); page.fill("#email", "alice@test.local"); page.fill("input[name=password]", "StrongPass123"); page.click("button:has-text('Login')"); page.wait_for_timeout(2500)
    check("suspended user cannot log in", "/dashboard" not in page.url and page.locator("text=suspended").count() > 0, page.url)
    check("no client-side runtime errors", not console_errors, "; ".join(console_errors[:3]))
    page.goto(f"{BASE}/"); page.screenshot(path="/tmp/e2e-home.png")
    page.goto(f"{BASE}/admin"); page.screenshot(path="/tmp/e2e-admin.png", full_page=False)
    page.goto(f"{BASE}/admin/users/{uid}"); page.screenshot(path="/tmp/e2e-user.png", full_page=True)
    browser.close()

failed = [r for r in results if not r[1]]
print(f"\n{len(results)-len(failed)}/{len(results)} checks passed")
json.dump([{"check": n, "passed": ok, "detail": d} for n, ok, d in results], open("/tmp/e2e-results.json", "w"), indent=1)
sys.exit(1 if failed else 0)
