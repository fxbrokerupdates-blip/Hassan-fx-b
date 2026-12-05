"""Read-only desktop acceptance sweep; requires a running site and Playwright.
Usage: FX_DESKTOP_BASE=http://localhost:3100 python3 tests/e2e/desktop_smoke.py
No database resets, signups, or admin writes. Screenshots are local artifacts.
"""
import os
import json
from desktop_capture_manifest import ROUTES, WIDTHS, MEMBER_ROUTES, AUTH_ROUTES, ADMIN_NAV, ADMIN_EXTRA, route_filename, run_identity, REFERENCE_CAPTURES, reference_filename, png_dimensions
from pathlib import Path
from playwright.sync_api import sync_playwright, TimeoutError as PlaywrightTimeout

BASE = os.environ.get("FX_DESKTOP_BASE", "http://localhost:3100").rstrip("/")
OUT = Path(os.environ.get("FX_DESKTOP_ARTIFACTS", "/tmp/fx-desktop-smoke"))
# Use a disposable authorized test member session, never a production owner's session.
MODE = os.environ.get("FX_DESKTOP_MODE", "all")
if MODE not in ("all", "guest", "auth"):
    raise SystemExit("Invalid FX_DESKTOP_MODE")
def available_state(key):
    state = os.environ.get(key)
    return state if state and Path(state).is_file() else None
MEMBER_STATE = available_state("FX_DESKTOP_MEMBER_STATE")
ADMIN_STATE = available_state("FX_DESKTOP_ADMIN_STATE")
failures = []

def check(condition, message):
    print(("PASS " if condition else "FAIL ") + message)
    if not condition:
        failures.append(message)

def no_document_overflow(page, label):
    details = page.evaluate("""() => {
        const width = document.documentElement.clientWidth;
        const content = Math.max(document.documentElement.scrollWidth, document.body.scrollWidth);
        const offenders = content > width + 1 ? Array.from(document.querySelectorAll('main *')).filter(el => {
            const rect = el.getBoundingClientRect();
            if (rect.right <= width + 1 || rect.width < 1) return false;
            for (let parent = el.parentElement; parent && parent !== document.body; parent = parent.parentElement) {
                if (['auto','scroll','hidden','clip'].includes(getComputedStyle(parent).overflowX) && parent.getBoundingClientRect().right <= width + 1) return false;
            }
            return true;
        }).slice(0,8).map(el => ({tag: el.tagName, class: String(el.className).slice(0,180), right: Math.round(el.getBoundingClientRect().right)})) : [];
        return {width, content, offenders};
    }""")
    check(details["content"] <= details["width"] + 1, label + f" no document overflow: {details}")

def prepare_capture(page, first_home=False):
    # Dismiss analytics through its genuine consent control and allow visible art to load.
    consent = page.get_by_role("button", name="Essential only", exact=True)
    if first_home:
        # SSR intentionally hides consent until client hydration. Wait only on the first home capture.
        try: consent.wait_for(state="visible", timeout=2500)
        except PlaywrightTimeout: pass
    if consent.is_visible():
        consent.click()
        consent.wait_for(state="hidden",timeout=5000)
    page.evaluate("""async () => {
        await Promise.race([Promise.all(Array.from(document.images).filter(img => {
            const rect = img.getBoundingClientRect(); return rect.width > 0 && rect.height > 0 && rect.top < innerHeight && rect.bottom > 0;
        }).map(img => img.decode().catch(() => {}))), new Promise(resolve => setTimeout(resolve, 4000))]);
    }""")

OUT.mkdir(parents=True, exist_ok=True)
if MODE in ("guest", "all") and (list(OUT.glob("*.png")) or list(OUT.glob("route-manifest-*.json"))):
    raise SystemExit("Refusing stale desktop capture directory")
if MODE == "auth":
    previous = json.loads((OUT / "route-manifest-guest.json").read_text())
    if previous["run"] != run_identity():
        raise SystemExit("Guest screenshot manifest belongs to a different run")
records = []

def reset_capture_scroll(page):
    # CSS smooth scrolling can otherwise leave sticky headers halfway down a capture.
    page.evaluate("window.scrollTo({top:0,left:0,behavior:'instant'})")
    page.wait_for_function("window.scrollY === 0 && window.scrollX === 0")
    page.evaluate("new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))")

def capture_route(page, width, kind, route):
    reset_capture_scroll(page)
    filename = route_filename(width, kind, route)
    path = OUT / filename
    if path.exists():
        raise ValueError(f"Duplicate route screenshot: {filename}")
    page.screenshot(path=str(path), animations="disabled")
    records.append([width, kind, route, filename])

def capture_approval(page, prefix, creator_selector):
    # Decode lazy images before full-page capture, including below-fold cards.
    for selector, suffix in ((".fx-partner-strip", "partners"), (creator_selector, "creators")):
        section = page.locator(selector).filter(visible=True).first
        section.scroll_into_view_if_needed()
        for img in section.locator("img").all():
            img.scroll_into_view_if_needed()
            page.wait_for_function("(el)=>el.complete&&el.naturalWidth>0", arg=img.element_handle(), timeout=10000)
        section.screenshot(path=str(OUT / f"1440-{prefix}-{suffix}.png"), animations="disabled")
    reset_capture_scroll(page)
    page.evaluate("""async () => {
        const imgs=Array.from(document.images).filter(i=>i.getClientRects().length && i.clientWidth>0);
        imgs.forEach(i=>i.loading='eager');
        await Promise.race([Promise.all(imgs.map(i=>i.decode().catch(()=>{}))), new Promise(r=>setTimeout(r,5000))]);
    }""")
    reset_capture_scroll(page)
    page.screenshot(path=str(OUT / f"1440-{prefix}-full.png"), full_page=True, animations="disabled")
    reset_capture_scroll(page)

with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        errors = []
        if MODE != "auth":
            context = browser.new_context(viewport={"width": width, "height": 900})
            page = context.new_page()
            page.on("pageerror", lambda e: errors.append(str(e)))
            for route in ROUTES:
                errors.clear()
                label = f"{width}px {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator("main#main").wait_for(state="visible", timeout=10000)
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok, label + " HTTP")
                    if route == "/":
                        check(page.get_by_role("navigation",name="Main desktop navigation").is_visible(), label + " horizontal primary navigation")
                        page.locator(".fx-v2-cms-menu summary").click()
                        check(page.get_by_role("navigation",name="Main",exact=True).is_visible(), label + " accessible CMS navigation")
                        page.locator(".fx-v2-cms-menu summary").click()
                        check(not page.locator(".fx-public-terminal-sidebar").is_visible(), label + " full-width landing")
                    elif route in ("/brokers","/market-quotes","/market-intelligence","/news","/economic-calendar","/trading-calculators","/ib-directory","/ib-programs"):
                        check(not page.locator(".fx-public-terminal-sidebar").is_visible(), label + " full-width reference layout")
                        check(page.get_by_role("navigation",name="Main desktop navigation").is_visible(), label + " desktop navigation")
                    elif route not in ("/maintenance", "/setup-required", "/account-suspended"):
                        check(not page.locator(".fx-public-terminal-sidebar").is_visible(), label + " unified full-width public layout")
                        check(page.get_by_role("navigation",name="Main desktop navigation").is_visible(), label + " unified desktop navigation")
                    dimensions = page.evaluate("""() => ({
                        viewport: document.documentElement.clientWidth,
                        content: Math.max(document.documentElement.scrollWidth, document.body.scrollWidth)
                    })""")
                    check(dimensions["content"] <= dimensions["viewport"] + 1,
                          label + f" horizontal overflow: {dimensions}")
                    check(not errors, label + " runtime errors: " + "; ".join(errors))

                    prepare_capture(page, first_home=route == "/")
                    capture_route(page, width, "public", route)
                    if route == "/":
                        actions = page.locator(".fx-reference-hero-actions")
                        check(actions.get_by_role("link",name="Explore Updates").is_visible() and actions.get_by_role("link",name="Explore Updates").get_attribute("href")=="/news",label+" primary CMS hero action")
                        check(actions.get_by_role("link",name="Get Daily Free Tools").is_visible() and actions.get_by_role("link",name="Get Daily Free Tools").get_attribute("href")=="/free-tools",label+" secondary CMS hero action")
                        check(page.locator(".fx-reference-news-bar a").is_visible(),label+" desktop gold news bar")
                        check(page.locator(".fx-reference-hero-chips a").count() == 4,label+" configured hero chips")
                        clocks = page.locator(".fx-reference-home").get_by_role("region", name="Market sessions")
                        check(clocks.is_visible(), label + " market sessions visible")
                        for city in ("Sydney", "Tokyo", "London", "New York"):
                            check(clocks.get_by_text(city, exact=True).is_visible(), label + " session " + city)
                        clocks.screenshot(path=str(OUT / f"{width}-home-sessions.png"),animations="disabled")
                        check(page.locator(".fx-reference-news-pair").bounding_box()["y"] < page.locator(".fx-pro-ticker").bounding_box()["y"],label+" news before research ticker")
                        check(not page.get_by_role("button",name="Essential only",exact=True).is_visible(),label+" capture consent resolved")
                        for selector in (".fx-reference-creators", ".fx-partner-strip"):
                            group = page.locator(selector).filter(visible=True).first
                            if group.count():
                                group.scroll_into_view_if_needed()
                                for img in group.locator("img").all():
                                    img.scroll_into_view_if_needed()
                                    img.wait_for(state="visible")
                                    page.wait_for_function("(el) => el.complete", arg=img.element_handle(), timeout=10000)
                                    check(img.evaluate("(el) => el.naturalWidth > 0"), label + " loaded card image")
                        if width == 1440:
                            capture_approval(page, "home", ".fx-reference-creators")
                        reset_capture_scroll(page)
                        search = page.get_by_role("search").filter(has=page.get_by_role("textbox", name="Search the website"))
                        search.get_by_role("textbox").fill("gold")
                        search.get_by_role("button", name="Search").click()
                        page.wait_for_url("**/search?q=gold", timeout=10000)
                        check(page.locator("main#main").is_visible(), label + " search navigation")
                        page.goto(BASE + "/", wait_until="domcontentloaded")
                        page.evaluate("document.fonts.ready")
                    if route in ("/contact", "/legal"):
                        page.locator(".fx-pro-more summary").click()
                        current = page.locator(".fx-pro-more a[aria-current='page']")
                        check(current.count() == 1 and current.is_visible(),
                              label + " visible active More resources link")
                        page.locator(".fx-pro-more summary").click()
                except Exception as exc:
                    check(False, label + " " + str(exc))
            for route in AUTH_ROUTES:
                errors.clear()
                label = f"{width}px auth {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator("main#main").wait_for(state="visible")
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok, label + " HTTP")
                    check(page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), label + " no overflow")
                    check(not errors, label + " runtime errors")
                    capture_route(page, width, "auth", route)
                except Exception as exc:
                    check(False, label + " " + str(exc))
            context.close()
        if MODE != "guest" and MEMBER_STATE:
            member = browser.new_context(viewport={"width": width, "height": 900}, storage_state=MEMBER_STATE)
            page = member.new_page()
            page.on("pageerror", lambda e: errors.append(str(e)))
            for route in MEMBER_ROUTES:
                errors.clear()
                label = f"{width}px member {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator("main#main").wait_for(state="visible", timeout=10000)
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok and "/dashboard" in page.url, label + " authenticated HTTP")
                    check(page.locator(".fx-terminal-sidebar").is_visible(), label + " member sidebar")
                    no_document_overflow(page, label)
                    check(not errors, label + " runtime errors: " + "; ".join(errors))
                    if route in ("/dashboard/brokers", "/dashboard/broker-directory"):
                        current = page.locator('.fx-terminal-sidebar nav a[aria-current="page"]')
                        check(current.count() == 1 and current.get_attribute("href") == route, label + " unique active link")
                    if route == "/dashboard":
                        overview = page.locator(".fx-member-overview")
                        clocks = overview.get_by_role("region", name="Market sessions")
                        check(clocks.is_visible(), label + " market sessions visible")
                        for city in ("Sydney", "Tokyo", "London", "New York"):
                            check(clocks.get_by_text(city, exact=True).is_visible(), label + " session " + city)
                        impact = overview.locator(".fx-member-calendar-impact")
                        check(impact.count() > 0, label + " populated calendar impact labels")
                        for item in impact.all():
                            check(item.evaluate("""el => {
                                const range = document.createRange(); range.selectNodeContents(el);
                                return range.getClientRects().length === 1 &&
                                    el.scrollWidth <= el.clientWidth + 1;
                            }"""), label + " single-line calendar impact label")
                        check(overview.get_by_role("link", name="Trading plan", exact=True).get_attribute("href") == "/dashboard/trader#plan", label + " trading plan shortcut")
                        check(overview.get_by_role("link", name="Account settings", exact=True).get_attribute("href") == "/dashboard/settings", label + " settings shortcut")
                        clocks.screenshot(path=str(OUT / f"{width}-dashboard-sessions.png"),animations="disabled")
                        reset_capture_scroll(page)
                        menu = page.locator(".fx-member-profile-menu")
                        menu.locator("summary").click()
                        check(menu.get_by_role("link", name="My profile").is_visible(), label + " account menu opens")
                        page.keyboard.press("Escape")
                        check(not menu.get_by_role("link", name="My profile").is_visible(), label + " account menu closes with Escape")

                    prepare_capture(page)
                    capture_route(page, width, "member", route)
                    if width == 1440 and route == "/dashboard":
                        capture_approval(page, "dashboard", ".fx-member-creators")
                except Exception as exc:
                    check(False, label + " " + str(exc))
            member.close()
        if MODE != "guest" and ADMIN_STATE:
            admin = browser.new_context(viewport={"width": width, "height": 900}, storage_state=ADMIN_STATE)
            page = admin.new_page()
            page.on("pageerror", lambda e: errors.append(str(e)))
            page.goto(BASE + "/admin")
            page.locator(".fx-admin-shell").wait_for()
            sidebar = page.locator(".fx-terminal-sidebar nav a")
            page.wait_for_function("(n) => document.querySelectorAll('.fx-terminal-sidebar nav a').length >= n", arg=len(ADMIN_NAV), timeout=15000)
            links = sidebar.evaluate_all("(nodes) => nodes.map(n => n.getAttribute('href'))")
            check(set(links) == set(ADMIN_NAV), f"{width}px admin all {len(ADMIN_NAV)} sidebar links")
            routes = list(dict.fromkeys([*ADMIN_NAV, *ADMIN_EXTRA]))
            # Include the real disposable member profile and an existing CMS record.
            page.goto(BASE + "/admin/users")
            user_link = page.locator("main a[href^='/admin/users/']").first
            user_link.wait_for(state="visible")
            routes.append(user_link.get_attribute("href"))
            page.goto(BASE + "/admin/r/brokers")
            edit_link = page.locator("main tbody a[href^='/admin/r/brokers/']").first
            edit_link.wait_for(state="visible")
            routes.append(edit_link.get_attribute("href"))
            check(len(routes) == 50, f"{width}px admin fixed 50-route inventory")
            for route in routes:
                errors.clear()
                label = f"{width}px admin {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator(".fx-admin-shell main#main").wait_for(state="visible")
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok, label + " HTTP")
                    no_document_overflow(page, label)
                    check(not errors, label + " runtime errors: " + "; ".join(errors))

                    prepare_capture(page)
                    check(not errors, label + " post-render runtime errors: " + "; ".join(errors))
                    capture_route(page, width, "admin", route)
                except Exception as exc:
                    check(False, label + " " + str(exc))
            admin.close()
    # Separate exact source-image dimensions, never approximated by the 900px sweep.
    for name,kind,route,width,height in REFERENCE_CAPTURES:
        if (MODE == "guest" and kind != "public") or (MODE == "auth" and kind != "member"):
            continue
        if kind == "member" and not MEMBER_STATE:
            check(False, "Reference workspace session missing")
            continue
        context=browser.new_context(viewport={"width":width,"height":height},device_scale_factor=1,**({"storage_state":MEMBER_STATE} if kind=="member" else {}))
        page=context.new_page()
        errors=[]
        page.on("pageerror", lambda e: errors.append(str(e)))
        label=f"Exact reference {name} {width}x{height}"
        try:
            response=page.goto(BASE+route,wait_until="domcontentloaded",timeout=30000)
            page.locator("main#main").wait_for(state="visible",timeout=10000)
            page.evaluate("document.fonts.ready")
            check(response is not None and response.ok and (kind!="member" or "/dashboard" in page.url),label+" HTTP")
            prepare_capture(page,first_home=route=="/")
            no_document_overflow(page,label)
            reset_capture_scroll(page)
            path=OUT/reference_filename(name,width,height)
            if path.exists(): raise ValueError("Duplicate reference capture")
            page.screenshot(path=str(path),animations="disabled")
            check(png_dimensions(path)==(width,height),label+" exact dimensions")
            check(not errors,label+" runtime errors")
        except Exception as exc:
            check(False,label+" "+str(exc))
        finally:
            context.close()
    browser.close()
if MODE != "guest" and not MEMBER_STATE:
    check(False, "authenticated member session unavailable")
if MODE != "guest" and not ADMIN_STATE:
    check(False, "authenticated admin session unavailable")
if not failures:
    for mode, kinds in (("guest", {"public","auth"}), ("auth", {"member","admin"})):
        if MODE not in ("all", mode):
            continue
        path = OUT / f"route-manifest-{mode}.json"
        path.write_text(json.dumps({"run":run_identity(),"mode":mode,"records":[r for r in records if r[1] in kinds]},indent=2))
print(f"{len(failures)} failed checks; screenshots: {OUT}")
raise SystemExit(1 if failures else 0)
