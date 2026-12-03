"""Read-only desktop acceptance sweep; requires a running site and Playwright.
Usage: FX_DESKTOP_BASE=http://localhost:3100 python3 tests/e2e/desktop_smoke.py
No database resets, signups, or admin writes. Screenshots are local artifacts.
"""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright, TimeoutError as PlaywrightTimeout

BASE = os.environ.get("FX_DESKTOP_BASE", "http://localhost:3100").rstrip("/")
OUT = Path(os.environ.get("FX_DESKTOP_ARTIFACTS", "/tmp/fx-desktop-smoke"))
ROUTES = (
    "/", "/brokers", "/compare-brokers", "/broker-regulation",
    "/broker-warnings", "/broker-promotions", "/broker-updates",
    "/trading-updates", "/news", "/economic-calendar", "/market-quotes",
    "/market-intelligence", "/currency-strength", "/market-sentiment",
    "/central-banks", "/macroeconomic-data", "/free-tools",
    "/trading-calculators", "/ib-programs", "/ib-directory", "/community",
    "/search?q=gold", "/about", "/contact", "/legal", "/advertise",
    "/newsletter", "/privacy", "/terms", "/disclaimer",
    "/free-tools/banner-prompts", "/free-tools/video-scripts",
    "/brokers/desktop-profile-fixture", "/news/sample-northbridge-markets-publishes-quarterly-trading-volume-report",
    "/category/broker-news", "/maintenance", "/setup-required", "/account-suspended",
)
WIDTHS = (1024, 1280, 1366, 1440, 1920)
MEMBER_ROUTES = (
    "/dashboard", "/dashboard/market-watch", "/dashboard/broker-directory",
    "/dashboard/brokers", "/dashboard/trader", "/dashboard/calendar",
    "/dashboard/news?type=all", "/dashboard/news?type=broker", "/dashboard/news?type=trading",
    "/dashboard/tools", "/dashboard/prompts", "/dashboard/scripts", "/dashboard/studio",
    "/dashboard/ib", "/dashboard/community", "/dashboard/saved", "/dashboard/history",
    "/dashboard/notifications", "/dashboard/profile", "/dashboard/settings", "/dashboard/support",
)
# Use a disposable authorized test member session, never a production owner's session.
MODE = os.environ.get("FX_DESKTOP_MODE", "all")
if MODE not in ("all", "guest", "auth"):
    raise SystemExit("Invalid FX_DESKTOP_MODE")
def available_state(key):
    state = os.environ.get(key)
    return state if state and Path(state).is_file() else None
MEMBER_STATE = available_state("FX_DESKTOP_MEMBER_STATE")
ADMIN_STATE = available_state("FX_DESKTOP_ADMIN_STATE")
AUTH_ROUTES = ("/login", "/signup", "/forgot-password", "/reset-password", "/verify-email", "/signup/success", "/login/mfa")
ADMIN_NAV = ["/admin","/admin/live","/admin/analytics","/admin/rankings","/admin/content-performance","/admin/r/segments","/admin/reports","/admin/users","/admin/staff","/admin/r/requests","/admin/r/news?news_type=broker","/admin/r/news?news_type=trading","/admin/r/categories","/admin/r/brokers","/admin/r/regulations","/admin/r/promotions","/admin/r/reviews","/admin/ib","/admin/r/prompts","/admin/r/scripts","/admin/r/reports","/admin/community","/admin/media","/admin/r/sources","/admin/jobs","/admin/ai-studio","/admin/ai-settings","/admin/automation","/admin/homepage","/admin/r/ads","/admin/notifications","/admin/r/campaigns","/admin/r/subscribers","/admin/r/messages","/admin/r/enquiries","/admin/settings","/admin/r/flags","/admin/r/redirects","/admin/audit","/admin/health"]
ADMIN_EXTRA = ("/admin/analytics?tab=funnels", "/admin/analytics?tab=retention", "/admin/settings?tab=analytics",
               "/admin/r/news/new", "/admin/r/templates", "/admin/r/navigation", "/admin/r/footer", "/admin/r/social")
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
                        check(page.get_by_role("navigation",name="Main",exact=True).is_visible(), label + " horizontal CMS navigation")
                        check(not page.locator(".fx-public-terminal-sidebar").is_visible(), label + " full-width landing")
                    elif route not in ("/maintenance", "/setup-required", "/account-suspended"):
                        check(page.locator(".fx-public-terminal-sidebar").is_visible(), label + " sidebar")
                    dimensions = page.evaluate("""() => ({
                        viewport: document.documentElement.clientWidth,
                        content: Math.max(document.documentElement.scrollWidth, document.body.scrollWidth)
                    })""")
                    check(dimensions["content"] <= dimensions["viewport"] + 1,
                          label + f" horizontal overflow: {dimensions}")
                    check(not errors, label + " runtime errors: " + "; ".join(errors))
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-") or "home"
                    prepare_capture(page, first_home=route == "/")
                    page.screenshot(path=str(OUT / f"{width}-{name}.png"), animations="disabled")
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
                        page.evaluate("window.scrollTo(0,0)")
                        search = page.get_by_role("search").filter(has=page.get_by_role("textbox", name="Search the website"))
                        search.get_by_role("textbox").fill("gold")
                        search.get_by_role("button", name="Search").click()
                        page.wait_for_url("**/search?q=gold", timeout=10000)
                        check(page.locator("main#main").is_visible(), label + " search navigation")
                        page.goto(BASE + "/", wait_until="domcontentloaded")
                        page.evaluate("document.fonts.ready")
                    if route in ("/contact", "/legal"):
                        current = page.locator(".fx-side-more a[aria-current='page']")
                        check(current.count() == 1 and current.is_visible(),
                              label + " visible active More pages link")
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
                    page.screenshot(path=str(OUT / f"{width}-auth-{route.strip('/').replace('/', '-')}.png"), animations="disabled")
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
                        check(overview.get_by_role("link", name="Trading plan", exact=True).get_attribute("href") == "/dashboard/trader#plan", label + " trading plan shortcut")
                        check(overview.get_by_role("link", name="Account settings", exact=True).get_attribute("href") == "/dashboard/settings", label + " settings shortcut")
                        clocks.screenshot(path=str(OUT / f"{width}-dashboard-sessions.png"),animations="disabled")
                        page.evaluate("window.scrollTo(0,0)")
                        menu = page.locator(".fx-member-profile-menu")
                        menu.locator("summary").click()
                        check(menu.get_by_role("link", name="My profile").is_visible(), label + " account menu opens")
                        page.keyboard.press("Escape")
                        check(not menu.get_by_role("link", name="My profile").is_visible(), label + " account menu closes with Escape")
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-")
                    prepare_capture(page)
                    page.screenshot(path=str(OUT / f"{width}-{name}.png"), animations="disabled")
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
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-")
                    prepare_capture(page)
                    check(not errors, label + " post-render runtime errors: " + "; ".join(errors))
                    page.screenshot(path=str(OUT / f"{width}-{name}.png"), animations="disabled")
                except Exception as exc:
                    check(False, label + " " + str(exc))
            admin.close()
    browser.close()
if MODE != "guest" and not MEMBER_STATE:
    check(False, "authenticated member session unavailable")
if MODE != "guest" and not ADMIN_STATE:
    check(False, "authenticated admin session unavailable")
print(f"{len(failures)} failed checks; screenshots: {OUT}")
raise SystemExit(1 if failures else 0)
