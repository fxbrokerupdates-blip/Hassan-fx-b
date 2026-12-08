"""Step 03: exact-revision isolated public/member/admin sidebar acceptance."""
import json, os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect, TimeoutError as PlaywrightTimeout

BASE="http://localhost:3100"
assert os.environ["FX_ISOLATED_STACK"]=="1" and os.environ["NEXT_PUBLIC_SUPABASE_URL"]=="http://localhost:54321"
MODE=os.environ["FX_V3_MODE"]; SHA=os.environ["FX_V3_APP_SHA"]
OUT=Path(os.environ["FX_V3_ARTIFACTS"]);OUT.mkdir(parents=True,exist_ok=True)
assert not list(OUT.glob("*.png"))
WIDTHS=(360,390,430,768,1024,1280,1440,1920,2560)
MEMBER=os.environ["FX_DESKTOP_MEMBER_STATE"];ADMIN=os.environ["FX_DESKTOP_ADMIN_STATE"]
assert Path(MEMBER).is_file() and Path(ADMIN).is_file()
CASES=[
 ("public",None,"/broker-updates","/compare-brokers","Open menu","Menu","/news"),
 ("member",MEMBER,"/dashboard","/dashboard/brokers","Open menu","Member menu","/dashboard/brokers"),
 ("admin",ADMIN,"/admin/r/brokers","/admin/users","Open admin menu","Admin menu","/admin/users"),
]
ADMIN_NAV={"/admin","/admin/live","/admin/analytics","/admin/rankings","/admin/content-performance","/admin/r/segments","/admin/reports","/admin/users","/admin/staff","/admin/r/requests","/admin/r/news?news_type=broker","/admin/r/news?news_type=trading","/admin/r/categories","/admin/r/brokers","/admin/r/regulations","/admin/r/promotions","/admin/r/reviews","/admin/ib","/admin/r/prompts","/admin/r/scripts","/admin/r/reports","/admin/community","/admin/media","/admin/r/sources","/admin/jobs","/admin/ai-studio","/admin/ai-settings","/admin/automation","/admin/homepage","/admin/r/ads","/admin/notifications","/admin/r/campaigns","/admin/r/subscribers","/admin/r/messages","/admin/r/enquiries","/admin/settings","/admin/r/flags","/admin/r/redirects","/admin/audit","/admin/health"}
MEMBER_NAV={"/dashboard","/dashboard/market-watch","/dashboard/calendar","/dashboard/tools","/dashboard/news?type=broker","/dashboard/news?type=trading","/dashboard/news?type=all","/dashboard/prompts","/dashboard/scripts","/dashboard/studio","/dashboard/broker-directory","/dashboard/brokers","/dashboard/ib","/dashboard/trader","/dashboard/community","/dashboard/saved","/dashboard/history","/dashboard/notifications","/dashboard/profile","/dashboard/settings","/dashboard/support"}
records=[];interactions=[];failures=[]

def guard(route):
    u=urlparse(route.request.url)
    if u.scheme in ("http","https") and u.hostname not in ("localhost","127.0.0.1"):route.abort()
    else:route.continue_()

def load(page,route):
    response=page.goto(BASE+route,wait_until="domcontentloaded",timeout=45000)
    assert response and response.ok,(route,response.status if response else None)
    assert urlparse(page.url).path==urlparse(route).path,(route,page.url)
    page.locator("main#main").wait_for(timeout=10000)
    page.evaluate("document.fonts.ready")
    consent=page.get_by_role("button",name="Essential only",exact=True)
    try:consent.wait_for(state="visible",timeout=1500)
    except PlaywrightTimeout:pass
    if consent.is_visible():consent.click();expect(consent).to_be_hidden()
    page.evaluate("""async()=>{await Promise.race([Promise.all([...document.images].filter(e=>e.getBoundingClientRect().top<innerHeight&&e.getBoundingClientRect().bottom>0).map(e=>e.decode().catch(()=>{}))),new Promise(r=>setTimeout(r,4000))]);}""")

def capture(page,width,scope,kind):
    filename=f"{width}-{scope}-{kind}.png"
    page.screenshot(path=str(OUT/filename),animations="disabled")
    records.append({"width":width,"scope":scope,"kind":kind,"file":filename})

def contained(page):
    dims=page.evaluate("()=>({width:document.documentElement.clientWidth,scroll:Math.max(document.documentElement.scrollWidth,document.body.scrollWidth)})")
    assert dims["scroll"]<=dims["width"]+2,dims

def assert_inventory(nav,scope):
    hrefs=nav.locator("a").evaluate_all("els=>els.map(e=>e.getAttribute('href'))")
    assert len(hrefs)==len(set(hrefs)),("duplicate routes",scope,hrefs)
    if scope=="admin":assert set(hrefs)==ADMIN_NAV,("admin routes",ADMIN_NAV-set(hrefs),set(hrefs)-ADMIN_NAV)
    if scope=="member":assert set(hrefs)==MEMBER_NAV,("member routes",MEMBER_NAV-set(hrefs),set(hrefs)-MEMBER_NAV)

def check_active(nav,href):
    active=nav.locator('a[aria-current="page"]')
    expect(active).to_have_count(1)
    expect(active).to_have_attribute("href",href)

def desktop(page,width,scope,start,next_route):
    side=page.locator(f'[data-v3-sidebar="{scope}"]')
    expect(side).to_be_visible()
    expand=side.get_by_role("button",name="Expand sidebar",exact=True)
    collapse=side.get_by_role("button",name="Collapse sidebar",exact=True)
    expect(collapse).to_be_visible()
    expect(side).to_have_css("width","210px")
    nav=side.locator("nav")
    assert_inventory(nav,scope)
    expected=start
    check_active(nav,expected)
    main=page.locator("main#main")
    before=main.bounding_box()["width"]
    capture(page,width,scope,"expanded")
    collapse.focus();page.keyboard.press("Enter")
    expect(side).to_have_attribute("data-collapsed","true")
    expect(side).to_have_css("width","60px")
    expect(expand).to_be_focused()
    assert page.evaluate(f"localStorage.getItem('fxbu_sidebar_v3_{scope}')")=="collapsed"
    after=main.bounding_box()["width"]
    dimensions=main.evaluate("e=>({width:e.getBoundingClientRect().width,maxWidth:getComputedStyle(e).maxWidth,container:e.parentElement.getBoundingClientRect().width})")
    assert after>=before+145,("content width did not grow",before,after,dimensions)
    if scope!="public":assert dimensions["maxWidth"]=="none" and abs(dimensions["width"]-dimensions["container"])<=2,dimensions
    contained(page)
    first=nav.locator("a.fx-v3-sidebar-link:visible").first
    first.focus()
    expect(first).to_be_focused()
    tip=page.get_by_role("tooltip")
    expect(tip).to_be_visible()
    assert first.get_attribute("aria-describedby")==tip.get_attribute("id")
    expect(first).to_have_css("outline-width","2px")
    label=first.get_attribute("aria-label")
    assert label and tip.inner_text()
    capture(page,width,scope,"collapsed-tooltip")
    page.keyboard.press("Escape");expect(tip).to_be_hidden()
    capture(page,width,scope,"collapsed")
    # Real reload and real navigation must retain collapsed preference.
    page.reload(wait_until="domcontentloaded")
    expect(side).to_have_attribute("data-collapsed","true")
    expect(side).to_have_css("width","60px")
    load(page,next_route)
    # /compare-brokers is intentionally a full-width reference page; return to
    # contextual /broker-updates to check persistence, without adding a sidebar there.
    if scope=="public":
        expect(page.locator('main>.fx-page-heading[data-full-width="true"]')).to_have_count(1)
        expect(side).to_be_hidden()
        assert page.locator(".fx-public-terminal-shell").evaluate("e=>getComputedStyle(e).display")=="block"
        assert page.locator("main#main").bounding_box()["width"]>=width-2
        contained(page)
        load(page,start)
    expect(side).to_have_attribute("data-collapsed","true")
    expect(side).to_have_css("width","60px")
    expand.click()
    expect(side).to_have_css("width","210px")
    assert page.evaluate(f"localStorage.getItem('fxbu_sidebar_v3_{scope}')")=="expanded"
    contained(page)
    if scope=="public":
        sub=side.locator('summary[aria-label="Brokers subpages"]')
        sub.focus();page.keyboard.press("Enter")
        link=side.get_by_role("link",name="Compare brokers",exact=True)
        expect(link).to_be_visible();link.click();expect(page).to_have_url(BASE+"/compare-brokers")
        expect(side).to_be_hidden()
        contained(page)
    else:
        check_active(nav,next_route)
        # Playwright has locators are relative to each candidate details element.
        # A locator rooted at the sidebar/nav incorrectly requires a nested sidebar.
        section=nav.locator("details.fx-v3-sidebar-group").filter(has=page.locator(f'a[href="{next_route}"]'))
        expect(section).to_have_count(1)
        expect(section).to_have_attribute("open","")
        child=section.locator(f'a[href="{next_route}"]')
        expect(child).to_be_visible()
        summary=section.locator("summary")
        summary.focus();expect(summary).to_be_focused();page.keyboard.press("Enter")
        expect(section).not_to_have_attribute("open","")
        expect(child).to_be_hidden()
        page.keyboard.press("Enter");expect(section).to_have_attribute("open","")
        expect(child).to_be_visible()
        assert section.evaluate("e=>e.contains(document.activeElement)"),"group keyboard focus lost"
        if scope=="admin":
            load(page,"/admin/r/news?news_type=trading")
            check_active(side.locator("nav"),"/admin/r/news?news_type=trading")
        else:
            load(page,"/dashboard/news?type=broker")
            check_active(side.locator("nav"),"/dashboard/news?type=broker")
    interactions.append({"width":width,"scope":scope,"expanded":210,"collapsed":60,"content_gain":after-before,"persistence":True,"tooltip":True,"active":True})

def mobile(page,width,scope,trigger_name,dialog_name,destination):
    side=page.locator(f'[data-v3-sidebar="{scope}"]')
    expect(side).to_be_hidden()
    trigger=page.get_by_role("button",name=trigger_name,exact=True)
    expect(trigger).to_be_visible()
    assert trigger.bounding_box()["height"]>=44 and trigger.bounding_box()["width"]>=44
    trigger.click()
    dialog=page.get_by_role("dialog",name=dialog_name,exact=True)
    expect(dialog).to_be_visible()
    expect(dialog.get_by_role("button",name="Close menu",exact=True)).to_be_focused()
    assert page.evaluate("document.body.style.overflow")=="hidden"
    nav=dialog.locator("nav")
    if scope!="public":assert_inventory(nav,scope)
    capture(page,width,scope,"drawer")
    for _ in range(32):
        page.keyboard.press("Tab")
        assert dialog.evaluate("e=>e.contains(document.activeElement)")
    page.keyboard.press("Escape")
    expect(dialog).to_be_hidden();expect(trigger).to_be_focused()
    assert page.evaluate("document.body.style.overflow")!="hidden"
    trigger.click()
    target=dialog.locator(f'nav a[href="{destination}"]').first
    expect(target).to_be_visible()
    assert target.bounding_box()["height"]>=44
    target.click();expect(page).to_have_url(BASE+destination)
    expect(dialog).to_be_hidden()
    contained(page)
    interactions.append({"width":width,"scope":scope,"mobile_drawer":True,"focus_trap":True,"navigation":True})

with sync_playwright() as p:
    browser=p.chromium.launch()
    for width in WIDTHS:
        for scope,state,start,next_route,trigger,dialog,destination in CASES:
            context=browser.new_context(viewport={"width":width,"height":900},device_scale_factor=1,reduced_motion="reduce",service_workers="block",**({"storage_state":state} if state else {}))
            context.route("**/*",guard);page=context.new_page();errors=[]
            page.on("pageerror",lambda error:errors.append(str(error)))
            try:
                load(page,start);capture(page,width,scope,"initial");contained(page)
                if MODE=="after":
                    if width>=1024:desktop(page,width,scope,start,next_route)
                    else:mobile(page,width,scope,trigger,dialog,destination)
                    if scope!="admin":
                        # No administrative navigation or usable admin route for ordinary users.
                        assert page.locator('a[href="/admin"]:visible').count()==0
                        page.goto(BASE+"/admin",wait_until="domcontentloaded")
                        assert urlparse(page.url).path!="/admin" or page.locator(".fx-admin-shell").count()==0
                    assert not errors,errors
                else:
                    load(page,next_route);capture(page,width,scope,"secondary")
            except Exception as err:
                failures.append({"width":width,"scope":scope,"error":str(err)})
                print("FAIL",width,scope,str(err),flush=True)
                page.screenshot(path=str(OUT/f"{width}-{scope}-failure.png"),animations="disabled")
            finally:context.close()
    browser.close()
expected=54 if MODE=="before" else 84
if len(records)!=expected:failures.append({"capture_count":len(records),"expected":expected})
if MODE=="after" and len(interactions)!=27:failures.append({"interaction_count":len(interactions),"expected":27})
(OUT/"results.json").write_text(json.dumps({"application_sha":SHA,"mode":MODE,"captures":records,"interactions":interactions,"failures":failures},indent=2))
print(json.dumps({"sha":SHA,"mode":MODE,"captures":len(records),"interactions":len(interactions),"failures":failures}))
if failures:raise SystemExit(1)
