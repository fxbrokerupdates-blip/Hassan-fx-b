"""Read-only desktop acceptance sweep; requires a running site and Playwright.
Usage: FX_DESKTOP_BASE=http://localhost:3100 python3 tests/e2e/desktop_smoke.py
No database resets, signups, or admin writes. Screenshots are local artifacts.
"""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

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
AUTH_ROUTES = ("/login", "/signup", "/forgot-password", "/reset-password", "/verify-email", "/signup/success")
ADMIN_EXTRA = ("/admin/analytics?tab=funnels", "/admin/analytics?tab=retention", "/admin/settings?tab=analytics",
               "/admin/r/news/new", "/admin/r/templates", "/admin/r/navigation", "/admin/r/footer", "/admin/r/social")
failures = []

def check(condition, message):
    print(("PASS " if condition else "FAIL ") + message)
    if not condition:
        failures.append(message)

OUT.mkdir(parents=True, exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        if MODE != "auth":
            context = browser.new_context(viewport={"width": width, "height": 900})
            page = context.new_page()
            errors = []
            page.on("pageerror", lambda e: errors.append(str(e)))
            for route in ROUTES:
                errors.clear()
                label = f"{width}px {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator("main#main").wait_for(state="visible", timeout=10000)
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok, label + " HTTP")
                    check(page.locator(".fx-public-terminal-sidebar").is_visible(), label + " sidebar")
                    dimensions = page.evaluate("""() => ({
                        viewport: document.documentElement.clientWidth,
                        content: Math.max(document.documentElement.scrollWidth, document.body.scrollWidth)
                    })""")
                    check(dimensions["content"] <= dimensions["viewport"] + 1,
                          label + f" horizontal overflow: {dimensions}")
                    check(not errors, label + " runtime errors: " + "; ".join(errors))
                    if route == "/":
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
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-") or "home"
                    page.screenshot(path=str(OUT / f"{width}-{name}.png"), animations="disabled")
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
                    check(page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), label + " horizontal overflow")
                    check(not errors, label + " runtime errors: " + "; ".join(errors))
                    if route in ("/dashboard/brokers", "/dashboard/broker-directory"):
                        current = page.locator('.fx-terminal-sidebar nav a[aria-current="page"]')
                        check(current.count() == 1 and current.get_attribute("href") == route, label + " unique active link")
                    if route == "/dashboard":
                        menu = page.locator(".fx-member-profile-menu")
                        menu.locator("summary").click()
                        check(menu.get_by_role("link", name="My profile").is_visible(), label + " account menu opens")
                        page.keyboard.press("Escape")
                        check(not menu.get_by_role("link", name="My profile").is_visible(), label + " account menu closes with Escape")
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-")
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
            links = page.locator(".fx-terminal-sidebar nav a").evaluate_all("(nodes) => nodes.map(n => n.getAttribute('href'))")
            routes = list(dict.fromkeys(["/admin", *links, *ADMIN_EXTRA]))
            for route in routes:
                errors.clear()
                label = f"{width}px admin {route}"
                try:
                    response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=30000)
                    page.locator(".fx-admin-shell main#main").wait_for(state="visible")
                    page.evaluate("document.fonts.ready")
                    check(response is not None and response.ok, label + " HTTP")
                    check(page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), label + " no overflow")
                    check(not errors, label + " runtime errors: " + "; ".join(errors))
                    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-")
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
