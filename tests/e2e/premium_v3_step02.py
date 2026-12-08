"""Exact-revision, loopback-only Premium V3 header captures and interactions."""
import json, os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect, TimeoutError as PlaywrightTimeout

BASE="http://localhost:3100"
assert os.environ["FX_ISOLATED_STACK"]=="1" and os.environ["NEXT_PUBLIC_SUPABASE_URL"]=="http://localhost:54321"
MODE=os.environ["FX_V3_MODE"]
SHA=os.environ["FX_V3_APP_SHA"]
OUT=Path(os.environ["FX_V3_ARTIFACTS"])
OUT.mkdir(parents=True,exist_ok=True)
assert not list(OUT.glob("*.png")), "Refusing stale screenshot evidence"
WIDTHS=(360,390,430,768,1024,1280,1440,1920,2560)
PRIMARY=[("home","/"),("brokers","/brokers"),("markets","/market-quotes"),("news","/news"),("calendar","/economic-calendar"),("tools","/trading-calculators"),("ib","/ib-programs"),("workspace","/dashboard")]
STATE=os.environ["FX_DESKTOP_MEMBER_STATE"]
assert Path(STATE).is_file()
failures=[]; records=[]; interactions=[]; discovered=set()

def guard(route):
    u=urlparse(route.request.url)
    if u.scheme in ("http","https") and u.hostname not in ("localhost","127.0.0.1"): route.abort()
    else: route.continue_()

def load(page,route):
    response=page.goto(BASE+route,wait_until="domcontentloaded",timeout=45000)
    assert response and response.ok, (route,response.status if response else None)
    page.locator("main#main").wait_for(timeout=10000)
    page.evaluate("document.fonts.ready")
    consent=page.get_by_role("button",name="Essential only",exact=True)
    try: consent.wait_for(state="visible",timeout=1500)
    except PlaywrightTimeout: pass
    if consent.is_visible(): consent.click();expect(consent).to_be_hidden()
    page.evaluate("""async()=>{await Promise.race([Promise.all([...document.images].filter(e=>e.getBoundingClientRect().top<innerHeight&&e.getBoundingClientRect().bottom>0).map(e=>e.decode().catch(()=>{}))),new Promise(r=>setTimeout(r,4000))]);}""")
    assert urlparse(page.url).path==urlparse(route).path,(route,page.url)
    return response.status

def contained(page):
    dims=page.evaluate("()=>({width:document.documentElement.clientWidth,scroll:Math.max(document.documentElement.scrollWidth,document.body.scrollWidth)})")
    assert dims["scroll"]<=dims["width"]+2,dims

def screenshot(page,width,kind,route):
    slug=route.strip("/").replace("/","-") or "home"
    filename=f"{width}-{kind}-{slug}.png"
    page.screenshot(path=str(OUT/filename),animations="disabled")
    records.append({"width":width,"kind":kind,"route":route,"file":filename})

def open_primary(page,width,key):
    if width<1024:
        trigger=page.get_by_role("button",name="Open menu",exact=True)
        trigger.click()
        dialog=page.get_by_role("dialog",name="Menu",exact=True)
        expect(dialog).to_be_visible()
        return dialog.locator(f'[data-nav-mobile="{key}"]'),dialog
    header=page.locator("[data-v3-header]")
    primary=header.locator(f'[data-nav-primary="{key}"]')
    if primary.is_visible(): return primary,header.locator(".fx-v3-primary-links")
    header.get_by_role("button",name="More resources",exact=True).click()
    panel=header.locator("#v3-menu-more")
    expect(panel).to_be_visible()
    target=panel.locator(f'[data-nav-overflow="{key}"]')
    if not target.is_visible(): target.locator("..").locator("summary").click()
    expect(target).to_be_visible()
    return target,panel.locator(".fx-v3-overflow-groups")

def assert_active(page,width,key):
    target,scope=open_primary(page,width,key)
    expect(target).to_have_attribute("aria-current","page")
    expect(scope.locator('a[aria-current="page"]:visible')).to_have_count(1)
    if width<1024 or scope.evaluate("(e)=>e.closest('#v3-menu-more')!==null"):
        page.keyboard.press("Escape")
    contained(page)

def focus_visible(locator):
    locator.focus()
    assert locator.evaluate("e=>{const s=getComputedStyle(e);return s.outlineStyle!=='none'&&parseFloat(s.outlineWidth)>=1}"),"missing keyboard focus"

def verify_popovers(page,width):
    header=page.locator("[data-v3-header]")
    assert 56<=header.bounding_box()["height"]<=64
    if width<1024:
        trigger=header.get_by_role("button",name="Open menu",exact=True)
        assert trigger.bounding_box()["height"]>=44 and trigger.bounding_box()["width"]>=44
        trigger.click();dialog=page.get_by_role("dialog",name="Menu",exact=True)
        expect(dialog).to_be_visible()
        expect(dialog.get_by_role("button",name="Close menu")).to_be_focused()
        assert page.evaluate("document.body.style.overflow")=="hidden"
        for _ in range(30):
            page.keyboard.press("Tab")
            assert dialog.evaluate("e=>e.contains(document.activeElement)")
        for summary in dialog.locator("nav details summary").all():
            assert summary.bounding_box()["height"]>=44
            summary.click()
        discovered.update(dialog.locator("nav a").evaluate_all("els=>els.map(e=>e.getAttribute('href'))"))
        page.screenshot(path=str(OUT/f"{width}-mobile-drawer.png"),animations="disabled")
        page.keyboard.press("Escape");expect(dialog).to_be_hidden();expect(trigger).to_be_focused()
        assert page.evaluate("document.body.style.overflow")!="hidden"
        header.get_by_role("button",name="Search",exact=True).click()
        search=header.locator("#v3-menu-search")
        expect(search).to_be_visible()
        search.get_by_role("textbox").fill("gold")
        search.get_by_role("button",name="Search").click()
        expect(page).to_have_url(BASE+"/search?q=gold")
        expect(search).to_be_hidden()
        return
    # Wide menus and the compact overflow both preserve secondary links.
    for toggle in header.locator(".fx-v3-primary-links button").all():
        if not toggle.is_visible(): continue
        focus_visible(toggle);page.keyboard.press("Enter")
        expect(toggle).to_have_attribute("aria-expanded","true")
        panel=header.locator("#"+toggle.get_attribute("aria-controls"))
        expect(panel).to_be_visible()
        box=panel.bounding_box()
        assert box["x"]>=0 and box["x"]+box["width"]<=width+1,box
        discovered.update(panel.locator("a").evaluate_all("els=>els.map(e=>e.getAttribute('href'))"))
        page.keyboard.press("Escape");expect(panel).to_be_hidden();expect(toggle).to_be_focused()
    more=header.get_by_role("button",name="More resources",exact=True)
    focus_visible(more);page.keyboard.press("Enter")
    panel=header.locator("#v3-menu-more")
    expect(panel).to_be_visible()
    for summary in panel.locator("summary:visible").all():
        if not summary.evaluate("e=>e.parentElement.open"):summary.click()
    discovered.update(panel.locator("a").evaluate_all("els=>els.map(e=>e.getAttribute('href'))"))
    box=panel.bounding_box();assert box["x"]>=0 and box["x"]+box["width"]<=width+1,box
    page.screenshot(path=str(OUT/f"{width}-desktop-menu.png"),animations="disabled")
    page.locator("main#main").click(position={"x":3,"y":3})
    expect(panel).to_be_hidden()
    form=header.get_by_role("search")
    form.get_by_role("textbox").fill("gold");form.get_by_role("button",name="Search").click()
    expect(page).to_have_url(BASE+"/search?q=gold")

with sync_playwright() as p:
    browser=p.chromium.launch()
    for width in WIDTHS:
        for kind,state in [("guest",None),("member",STATE)]:
            context=browser.new_context(viewport={"width":width,"height":900},device_scale_factor=1,reduced_motion="reduce",service_workers="block",**({"storage_state":state} if state else {}))
            context.route("**/*",guard);page=context.new_page();errors=[]
            page.on("pageerror",lambda err:errors.append(str(err)))
            try:
                routes=[route for key,route in PRIMARY[:-1]]+["/login"] if kind=="guest" else ["/","/dashboard"]
                for route in routes:
                    load(page,route)
                    screenshot(page,width,kind,route)
                    if MODE=="after":contained(page)
                if MODE=="after":
                    load(page,"/")
                    if kind=="guest":
                        for key,route in PRIMARY:
                            if key=="workspace":continue
                            item,_=open_primary(page,width,key)
                            expect(item).to_have_attribute("href",route)
                            item.click();expect(page).to_have_url(BASE+route)
                            if width<1024:expect(page.get_by_role("dialog",name="Menu",exact=True)).to_be_hidden()
                            assert_active(page,width,key)
                            interactions.append({"width":width,"kind":kind,"route":route,"active":key})
                        load(page,"/")
                        verify_popovers(page,width)
                        load(page,"/")
                        item,_=open_primary(page,width,"workspace");item.click()
                        page.wait_for_url("**/login?**")
                    else:
                        header=page.locator("[data-v3-header]")
                        account=header.get_by_role("button",name="Account menu",exact=True)
                        expect(account).to_be_visible(timeout=15000)
                        account.focus();page.keyboard.press("Enter")
                        profile=header.get_by_role("link",name="My Profile",exact=True)
                        expect(profile).to_be_visible();page.keyboard.press("Escape")
                        expect(profile).to_be_hidden();expect(account).to_be_focused()
                        header.get_by_role("link",name="Notifications",exact=False).click()
                        expect(page).to_have_url(BASE+"/dashboard/notifications")
                        load(page,"/")
                        item,_=open_primary(page,width,"workspace");item.click()
                        expect(page).to_have_url(BASE+"/dashboard")
                        interactions.append({"width":width,"kind":kind,"route":"/dashboard","account":True})
                    assert not errors,errors
            except Exception as err:
                failures.append({"width":width,"kind":kind,"error":str(err)})
                print("FAIL",width,kind,str(err),flush=True)
                page.screenshot(path=str(OUT/f"{width}-{kind}-failure.png"),animations="disabled")
            finally:context.close()
    # Every discovered legitimate internal secondary destination must respond.
    if MODE=="after":
        context=browser.new_context(storage_state=STATE,viewport={"width":1440,"height":900})
        context.route("**/*",guard);page=context.new_page()
        for href in sorted(discovered):
            if not href or not href.startswith("/") or href.startswith("//"):continue
            try:
                response=page.goto(BASE+href,wait_until="domcontentloaded",timeout=45000)
                assert response and response.ok,(href,response.status if response else None)
                assert urlparse(page.url).path==urlparse(href).path,(href,page.url)
                interactions.append({"secondary":href,"http":response.status})
            except Exception as err:failures.append({"secondary":href,"error":str(err)})
        context.close()
    browser.close()
if len(records)!=90:failures.append({"inventory":len(records),"expected":90})
if MODE=="after" and len([x for x in interactions if "width" in x])!=72:failures.append({"interaction_inventory":len([x for x in interactions if "width" in x]),"expected":72})
(OUT/"results.json").write_text(json.dumps({"application_sha":SHA,"mode":MODE,"captures":records,"interactions":interactions,"failures":failures},indent=2))
print(json.dumps({"sha":SHA,"mode":MODE,"captures":len(records),"interactions":len(interactions),"failures":failures}))
if failures:raise SystemExit(1)
