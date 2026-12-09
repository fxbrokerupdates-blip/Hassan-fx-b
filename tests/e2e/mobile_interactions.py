"""Touch and persistence acceptance on the disposable stack; no external providers."""
import os, subprocess, time, re
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect

BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
STATE=os.environ["FX_DESKTOP_MEMBER_STATE"]
WIDTHS=(320,390,430)
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
def guard(route):
    url=urlparse(route.request.url)
    if url.scheme in ("http","https") and url.hostname not in ("localhost","127.0.0.1"):
        route.abort()
    else:
        route.continue_()
def goto(page,path):
    r=page.goto(BASE+path,wait_until="domcontentloaded")
    assert r and r.ok, path
    expect(page.locator("main#main")).to_be_visible()
def choice(page):
    banner=page.get_by_role("region",name="Privacy choices")
    expect(banner).to_be_visible(timeout=10000)
    banner.get_by_role("button",name="Essential only").tap()
    expect(banner).to_be_hidden()
def bounded(page,width):
    page.evaluate("document.fonts.ready")
    assert page.evaluate("document.documentElement.scrollWidth")<=width+1,page.url
def check_table_scroll(region):
    region.focus()
    expect(region).to_be_focused()
    if region.evaluate("(el) => el.scrollWidth > el.clientWidth"):
        region.press("ArrowRight")
        page=region.page
        page.wait_for_function("(el) => el.scrollLeft > 0",arg=region.element_handle(),timeout=3000)
        assert region.evaluate("(el) => el.scrollLeft > 0"),"Table cannot scroll independently"
        region.evaluate("(el) => { el.scrollLeft = 0; }")
def calculator(page,width):
    goto(page,"/trading-calculators")
    calc=page.locator(".fx-calculator-board")
    def result(label,value):
        card=calc.locator(".fx-calculator-result").filter(has=page.get_by_text(label,exact=True))
        expect(card).to_have_count(1)
        expect(card.locator("p").last).to_have_text(value)
    expected={"Risk budget":"10","Risk per 1 lot":"500","Risk-based lots":"0.02","Stop distance (pips)":"50","Pip value (example lots)":"0.2","Estimated margin":"22","Target P/L (gross)":"20","Stop loss amount (gross)":"10","Reward : risk":"2 : 1"}
    for label,value in expected.items(): result(label,value)
    stop=calc.get_by_label("Stop loss",exact=True)
    stop.tap()
    expect(stop).to_be_focused()
    assert stop.get_attribute("inputmode")=="decimal" and stop.bounding_box()["height"]>=44
    stop.fill("1.12")
    result("Risk-based lots","—")
    expect(calc.get_by_role("status")).to_contain_text("Enter a stop below entry")
    stop.fill("1.095")
    result("Risk-based lots","0.02")
    calc.get_by_label("Instrument preset").select_option("XAUUSD")
    expect(calc.get_by_label("Price units per pip")).to_have_value("0.1")
    calc.get_by_label("Entry price").fill("2600")
    stop.fill("2595")
    calc.get_by_label("Take profit").fill("2610")
    result("Risk-based lots","0.02")
    result("Stop distance (pips)","50")
    result("Pip value (example lots)","0.2")
    result("Target P/L (gross)","20")
    bounded(page,width)
def news_filters(page,width):
    goto(page,"/dashboard/news?type=broker")
    filters=page.get_by_role("search",name="Filter news")
    field=filters.get_by_role("textbox",name="Search",exact=True)
    field.tap()
    expect(field).to_be_focused()
    field.fill("fxmobileisolatednomatchingheadline")
    filters.get_by_role("combobox",name="Priority").select_option("hot")
    filters.get_by_role("button",name="Apply",exact=True).tap()
    expect(page).to_have_url(re.compile(r"type=broker.*q=fxmobileisolatednomatchingheadline.*priority=hot"))
    expect(page.get_by_text("No articles match these filters yet.",exact=False)).to_be_visible()
    filters.get_by_role("button",name="Clear filters").tap()
    expect(page).to_have_url(BASE+"/dashboard/news?type=broker")
    expect(filters.get_by_role("textbox",name="Search",exact=True)).to_have_value("")
    bounded(page,width)
def financial(page,width):
    goto(page,"/market-quotes")
    chart=page.get_by_role("region",name="Historical FX charts")
    expect(chart.get_by_role("img",name="EURUSD daily reference chart")).to_be_visible()
    chart.get_by_role("button",name="5D",exact=True).tap()
    chart.get_by_role("button",name="Show chart values").tap()
    expect(chart.get_by_role("table").locator("tbody tr")).to_have_count(5)
    expect(chart.get_by_role("row").filter(has_text="2000-01-06")).to_contain_text("1.10550")
    advanced=page.get_by_role("region",name="TradingView advanced chart")
    expect(advanced.locator("iframe")).to_have_count(0)
    advanced.get_by_role("button",name="Load interactive chart").tap()
    expect(advanced.locator("iframe")).to_have_attribute("src","/widgets/advanced-chart.html")
    assert advanced.locator("iframe").bounding_box()["width"]<=advanced.bounding_box()["width"]
    advanced.get_by_role("button",name="Hide interactive chart").tap()
    expect(advanced.locator("iframe")).to_have_count(0)
    bounded(page,width)
    goto(page,"/economic-calendar")
    page.get_by_label("Date range").select_option("all")
    # Calendar now uses accessible independent multi-select checkboxes.
    for control in page.get_by_role("checkbox",name=re.compile(r"^Calendar currency ")).all():
        control.set_checked(control.get_attribute("value")=="USD")
    for control in page.get_by_role("checkbox",name=re.compile(r"^Calendar impact ")).all():
        control.set_checked(control.get_attribute("value")=="High")
    expect(page.get_by_role("checkbox",name="Calendar currency USD")).to_be_checked()
    expect(page.get_by_role("checkbox",name="Calendar impact High")).to_be_checked()
    page.get_by_role("button",name="Apply",exact=True).tap()
    page.wait_for_url("**/economic-calendar?*currency=USD*impact=High*")
    from urllib.parse import parse_qs
    params=parse_qs(urlparse(page.url).query)
    assert params.get("exact")==["1"] and params.get("currency")==["USD"] and params.get("impact")==["High"],params
    expect(page.get_by_role("table").locator("tbody tr").first).to_be_visible()
    check_table_scroll(page.get_by_role("region",name="Economic calendar results"))
    for row in page.get_by_role("table").locator("tbody tr").all():
        expect(row.locator("td").nth(1)).to_have_text(re.compile(r"^(?:🇺🇸\s+)?USD$"))
        expect(row.locator("td").nth(2)).to_have_text("High")
    bounded(page,width)
    goto(page,"/currency-strength")
    page.get_by_role("navigation",name="Observation period").get_by_role("link",name="5D").tap()
    expect(page.get_by_role("navigation",name="Observation period").get_by_role("link",name="5D")).to_have_attribute("aria-current","page")
    expect(page.get_by_role("table").locator("tbody tr")).to_have_count(8)
    check_table_scroll(page.get_by_role("region",name="FX performance heatmap table"))
    bounded(page,width)
    goto(page,"/compare-brokers")
    first=page.get_by_role("combobox",name="Broker 1",exact=True)
    second=page.get_by_role("combobox",name="Broker 2",exact=True)
    expect(first).to_have_count(1)
    expect(second).to_have_count(1)
    expect(first.locator("option[value=desktop-profile-fixture]")).to_have_count(1)
    expect(second.locator("option[value=mobile-interaction-fixture]")).to_have_count(1)
    first.select_option("desktop-profile-fixture")
    second.select_option("mobile-interaction-fixture")
    page.get_by_role("button",name="Compare",exact=True).tap()
    expect(page.get_by_role("table").first).to_contain_text("Mobile Interaction Fixture")
    expect(page.get_by_role("table").first).to_contain_text("Desktop Profile Fixture")
    check_table_scroll(page.get_by_role("region",name="Broker comparison"))
    bounded(page,width)
    goto(page,"/market-sentiment")
    expect(page.locator(".fx-cot-table tbody tr")).to_have_count(7)
    bounded(page,width)
    calculator(page,width)
    news_filters(page,width)
    print(f"PASS {width}px historical chart, calendar filters, currency strength, broker comparison, COT, all nine calculator results, news filters and focusable scrolling tables",flush=True)
def member(page,width,uid):
    goto(page,"/dashboard/trader")
    journal=page.get_by_role("region",name="Trade journal")
    note=f"Mobile isolated {width}"
    entry=journal.get_by_label("Entry price")
    entry.tap()
    expect(entry).to_be_focused()
    assert entry.get_attribute("inputmode")=="decimal" and entry.bounding_box()["height"]>=44
    entry.fill("1.25")
    journal.get_by_label("Lots",exact=True).fill("0.02")
    journal.get_by_label("Notes",exact=True).fill(note)
    journal.get_by_role("button",name="Record trade").tap()
    expect(journal.get_by_text(note,exact=True)).to_be_visible()
    assert sql(f"select count(*) from personal_trade_journal where user_id='{uid}' and notes='{note}' and closed_at is null")=="1"
    current=journal.locator("article").filter(has=page.get_by_text(note,exact=True))
    expect(current).to_have_count(1)
    current.get_by_label("Exit price").fill("1.26")
    current.get_by_label("Net P/L (USD)",exact=True).fill("20")
    current.get_by_role("button",name="Record close").tap()
    # Prior viewport entries also have net 20 USD; wait on this exact trade.
    expect(current.get_by_text("net 20 USD",exact=False)).to_be_visible()
    expect(current.get_by_role("button",name="Record close")).to_have_count(0)
    actual=sql(f"select count(*) from personal_trade_journal where user_id='{uid}' and notes='{note}' and closed_at is not null and net_pnl=20")
    assert actual=="1",f"Current {width}px trade did not persist: {actual}"
    watch=page.get_by_role("region",name="Watchlist")
    watch.get_by_label("Instrument").select_option("BTCUSD")
    watch.get_by_role("button",name="Add",exact=True).tap()
    expect(watch.get_by_text("BTCUSD · —",exact=True)).to_be_visible()
    assert sql(f"select count(*) from personal_watchlist where user_id='{uid}' and symbol='BTCUSD'")=="1"
    watch.get_by_role("button",name="Remove").tap()
    expect(watch.get_by_text("BTCUSD · —",exact=True)).to_have_count(0)
    bounded(page,width)
    goto(page,"/dashboard/profile")
    page.locator("#full_name").fill(f"Mobile Fixture {width}")
    page.get_by_role("button",name="Save profile").tap()
    expect(page.locator("#full_name")).to_have_value(f"Mobile Fixture {width}")
    deadline=time.monotonic()+10
    while sql(f"select full_name from profiles where id=\x27{uid}\x27")!=f"Mobile Fixture {width}" and time.monotonic()<deadline:
        time.sleep(.2)
    assert sql(f"select full_name from profiles where id='{uid}'")==f"Mobile Fixture {width}"
    goto(page,"/dashboard/settings")
    prefs=page.locator("#preferences")
    prefs.locator("input[name=markets][value=gold]").check()
    prefs.get_by_role("button",name="Save",exact=True).tap()
    expect(prefs.get_by_role("status")).to_contain_text("Preferences saved.")
    assert sql(f"select ('gold'=any(market_categories))::text from user_preferences where user_id='{uid}'")=="true"
    notify=page.locator("#notifications")
    notify.get_by_label("New daily banner prompts").uncheck()
    notify.get_by_role("button",name="Save",exact=True).tap()
    expect(notify.get_by_role("status")).to_contain_text("Notification preferences saved.")
    assert sql(f"select new_prompt::text from notification_preferences where user_id='{uid}'")=="false"
    goto(page,"/broker-updates")
    item=page.locator("article.fx-news-card").filter(has=page.get_by_role("link",name="Mobile isolated saved article",exact=True))
    expect(item).to_have_count(1)
    article_link=item.get_by_role("link",name="Mobile isolated saved article",exact=True)
    article_link.tap()
    expect(page).to_have_url(BASE+"/news/mobile-isolated-saved-article")
    expect(page.get_by_role("heading",name="Mobile isolated saved article",exact=True)).to_be_visible()
    goto(page,"/broker-updates")
    item=page.locator("article.fx-news-card").filter(has=page.get_by_role("link",name="Mobile isolated saved article",exact=True))
    expect(item).to_have_count(1)
    share=item.get_by_role("button",name="Share",exact=True)
    expect(share).to_be_visible()
    page.context.grant_permissions(["clipboard-read","clipboard-write"],origin=BASE)
    if not page.evaluate("Boolean(navigator.share)"):
        share.tap()
        page.wait_for_function("async () => (await navigator.clipboard.readText()).endsWith('/news/mobile-isolated-saved-article')")
    save=item.get_by_role("button",name="Save",exact=True)
    expect(save).to_be_enabled()
    with page.expect_response(lambda r: urlparse(r.url).path=="/api/saved" and r.request.method=="POST",timeout=15000) as response:
        save.tap()
    assert response.value.ok, f"Save API failed: HTTP {response.value.status}"
    assert response.value.json()=={"ok":True,"saved":True}
    expect(item.get_by_role("button",name="Remove from saved")).to_have_attribute("aria-pressed","true")
    aid=sql("select id from news_articles where slug='mobile-isolated-saved-article'")
    assert sql(f"select count(*) from saved_content where user_id='{uid}' and content_id='{aid}' and content_type='article'")=="1"
    assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="1"
    goto(page,"/broker-updates")
    expect(page.locator("article.fx-news-card").filter(has=page.get_by_role("link",name="Mobile isolated saved article",exact=True)).get_by_role("button",name="Remove from saved")).to_have_attribute("aria-pressed","true")
    # A separate anonymous context must not inherit the authenticated save state.
    guest=page.context.browser.new_context(viewport={"width":width,"height":844},is_mobile=True,has_touch=True)
    guest.route("**/*",guard)
    try:
        anonymous=guest.new_page()
        goto(anonymous,"/broker-updates")
        expect(anonymous.locator("article.fx-news-card").filter(has=anonymous.get_by_role("link",name="Mobile isolated saved article",exact=True)).get_by_role("button",name="Save",exact=True)).to_have_attribute("aria-pressed","false")
    finally:
        guest.close()
    goto(page,"/dashboard/saved")
    expect(page.locator("tbody tr")).to_have_count(1)
    page.get_by_role("button",name="Remove from saved").tap()
    expect(page.get_by_text("No saved items here yet.",exact=False)).to_be_visible()
    assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0"
    goto(page,"/brokers/mobile-interaction-fixture")
    page.get_by_role("button",name="Follow broker",exact=True).tap()
    expect(page.get_by_role("button",name="Following",exact=True)).to_be_visible()
    assert sql(f"select count(*) from favourite_brokers where user_id='{uid}'")=="1"
    page.get_by_role("button",name="Following",exact=True).tap()
    expect(page.get_by_role("button",name="Follow broker",exact=True)).to_be_visible()
    nid=sql("insert into notifications(title,category,audience,status) values ('Mobile isolated notification','announcement','{\"type\":\"all\"}','draft') returning id")
    sql(f"select public.deliver_notification('{nid}')")
    goto(page,"/dashboard/notifications")
    expect(page.get_by_text("Mobile isolated notification",exact=True).first).to_be_visible()
    page.get_by_role("button",name="Mark all as read").tap()
    expect(page.get_by_role("button",name="Mark read",exact=True)).to_have_count(0)
    assert sql(f"select count(*) from user_notifications where user_id='{uid}' and read_at is null")=="0"
    sql(f"delete from notifications where id='{nid}'")
    goto(page,"/dashboard/ib")
    profile=page.get_by_role("region",name="IB directory profile")
    profile.get_by_label("Display name").fill("Mobile IB Fixture")
    profile.get_by_label("Region").fill("Isolated region")
    profile.get_by_label("Bio").fill("Disposable listing only.")
    profile.get_by_label("I consent to publication",exact=False).check()
    profile.get_by_role("button",name="Submit for review").tap()
    expect(profile.get_by_text("Status: pending")).to_be_visible()
    evidence=page.get_by_role("region",name="Private verification evidence")
    evidence.get_by_label("Official source URL").fill("https://example.invalid/mobile-fixture")
    evidence.get_by_label("Evidence explanation").fill("Synthetic private evidence for touch testing only.")
    evidence.get_by_role("button",name="Submit private evidence").tap()
    expect(evidence.get_by_text("Evidence status: pending")).to_be_visible()
    enquiry=page.get_by_role("region",name="Partnership enquiry")
    program=sql("select id from ib_programs where title='Mobile isolated partnership'")
    enquiry.get_by_label("Program",exact=True).select_option(program)
    enquiry.get_by_label("Message").fill("Disposable mobile enquiry to platform staff.")
    enquiry.get_by_role("button",name="Submit private enquiry").tap()
    expect(page.get_by_role("status").filter(has_text="Private request submitted")).to_be_visible()
    assert sql(f"select count(*) from ib_partnership_requests where user_id='{uid}' and program_id='{program}' and status='pending'")=="1"
    sql(f"delete from ib_partnership_requests where user_id='{uid}' and program_id='{program}'")
    profile.get_by_role("button",name="Remove my listing").tap()
    expect(page.get_by_role("status").filter(has_text="Directory profile removed")).to_be_visible()
    assert sql(f"select count(*) from ib_verification_evidence where user_id='{uid}'")=="0"
    bounded(page,width)
    assert page.request.get(BASE+"/admin/ib").status==404
    print(f"PASS {width}px mobile journal, watchlist, profile, preferences, saved articles, favourite brokers, notifications and private IB forms",flush=True)

uid=sql("select id from profiles where email='desktop-member@test.local'")
assert uid
sql("insert into brokers(slug,name,is_sample) values ('mobile-interaction-fixture','Mobile Interaction Fixture',false)")
sql("insert into news_articles(slug,title,news_type,status,published_at,is_sample,noindex) values ('mobile-isolated-saved-article','Mobile isolated saved article','broker','published',now(),false,true)")
sql("insert into ib_programs(broker_id,program_kind,title,description,official_url,commission_basis,active) select id,'ib','Mobile isolated partnership','Synthetic fixture only','https://example.invalid/mobile-ib','volume',true from brokers where slug='mobile-interaction-fixture'")
with sync_playwright() as p:
    browser=p.chromium.launch()
    try:
        for width in WIDTHS:
            context=browser.new_context(viewport={"width":width,"height":844},is_mobile=True,has_touch=True,storage_state=STATE)
            context.route("**/*",guard)
            page=context.new_page()
            errors=[]
            page.on("pageerror",lambda e:errors.append(str(e)))
            try:
                goto(page,"/dashboard")
                choice(page)
                financial(page,width)
                member(page,width,uid)
                assert not errors,errors
            finally:
                context.close()
    finally:
        browser.close()
        sql(f"delete from personal_trade_journal where user_id='{uid}' and notes like 'Mobile isolated %'; delete from personal_watchlist where user_id='{uid}' and symbol='BTCUSD'; delete from saved_content where user_id='{uid}'; delete from ib_partnership_requests where user_id='{uid}'; delete from ib_directory_profiles where user_id='{uid}'; delete from notifications where title='Mobile isolated notification'; delete from news_articles where slug='mobile-isolated-saved-article'; delete from brokers where slug='mobile-interaction-fixture';")
