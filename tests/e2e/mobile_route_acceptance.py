"""Mobile baseline for public financial routes and member workspace.
Run on the existing isolated stack only; browser screenshots are private local evidence.
This does not test actual iOS hardware or third-party market providers.
"""
import os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect, TimeoutError as PlaywrightTimeout

BASE = os.environ.get("FX_DESKTOP_BASE", "http://localhost:3100").rstrip("/")
assert BASE in ("http://localhost:3100", "http://127.0.0.1:3100"), "Loopback only"
STATE = os.environ["FX_DESKTOP_MEMBER_STATE"]
assert Path(STATE).is_file(), "Disposable member session required"
OUT = Path(os.environ.get("FX_MOBILE_ARTIFACTS", "/tmp/fx-mobile-baseline"))
OUT.mkdir(parents=True, exist_ok=True)
WIDTHS = (320, 360, 375, 390, 414, 430)
PUBLIC = ("/", "/market-quotes", "/market-intelligence", "/economic-calendar", "/currency-strength",
          "/market-sentiment", "/brokers", "/compare-brokers", "/broker-regulation", "/news",
          "/trading-calculators", "/ib-programs", "/ib-directory", "/login", "/signup")
MEMBER = ("/dashboard", "/dashboard/market-watch", "/dashboard/trader", "/dashboard/calendar",
          "/dashboard/news?type=all", "/dashboard/tools", "/dashboard/ib",
          "/dashboard/profile", "/dashboard/settings", "/dashboard/notifications")
CAPTURE = {"/", "/market-quotes", "/trading-calculators", "/dashboard", "/dashboard/trader", "/dashboard/ib"}
failures = []

def route_guard(route):
    url = urlparse(route.request.url)
    if url.scheme in ("http", "https") and url.hostname not in ("localhost", "127.0.0.1"):
        route.abort()
    else:
        route.continue_()

with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        for routes, state in ((PUBLIC, None), (MEMBER, STATE)):
            context = browser.new_context(viewport={"width": width, "height": 844},
                                          is_mobile=True, has_touch=True,
                                          **({"storage_state": state} if state else {}))
            context.route("**/*", route_guard)
            page = context.new_page()
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            for path in routes:
                errors.clear()
                label = f"{width}px {path}"
                try:
                    response = page.goto(BASE + path, wait_until="domcontentloaded", timeout=30000)
                    assert response and response.ok, "HTTP failed"
                    assert urlparse(page.url).path == urlparse(path).path, "Unexpected route redirect"
                    expect(page.locator("main#main")).to_be_visible()
                    page.evaluate("document.fonts.ready")
                    consent = page.get_by_role("button", name="Essential only", exact=True)
                    if path in ("/", "/dashboard"):
                        # Wait for real client hydration before capturing a clean post-choice view.
                        try:
                            consent.wait_for(state="visible", timeout=3000)
                        except PlaywrightTimeout:
                            pass
                    if consent.is_visible():
                        consent.click()
                        expect(consent).to_be_hidden()
                    dimensions = page.evaluate("""() => ({
                        viewport: document.documentElement.clientWidth,
                        content: Math.max(document.documentElement.scrollWidth, document.body.scrollWidth)
                    })""")
                    assert dimensions["viewport"] == width, f"Incorrect viewport {dimensions}"
                    assert dimensions["content"] <= width + 1, f"Horizontal overflow {dimensions}"
                    assert not errors, errors
                    if path == "/":
                        summary = page.get_by_role("region", name="Mobile market summary")
                        expect(summary.get_by_text("Historical snapshot", exact=False)).to_be_visible()
                        expect(summary.get_by_role("link").filter(has_text="EUR/USD")).to_contain_text("1.10550")
                        brokers = page.get_by_role("region", name="Mobile broker research")
                        expect(brokers.get_by_role("link", name="Compare brokers", exact=True)).to_be_visible()
                        expect(brokers.get_by_text("Research listings, not rankings or endorsements.")).to_be_visible()
                        tools = page.get_by_role("region", name="Market tools")
                        expect(tools.get_by_role("link")).to_have_count(9)
                        expect(tools.get_by_role("link", name="Market Quotes Forex, gold & crypto")).to_be_visible()
                        mobile=page.locator(".fx-legacy-home")
                        expect(mobile.get_by_role("heading",level=1)).to_be_visible()
                        expect(brokers.get_by_role("link",name="Desktop Profile Fixture",exact=False)).to_be_visible()
                        for kind in ("broker","trading"):
                            panel=mobile.locator(f"section[aria-labelledby=panel-{kind}]")
                            expect(panel).to_be_visible()
                            expect(panel.get_by_role("link",name="View All",exact=True)).to_have_attribute("href",f"/{kind}-updates")
                        creators=mobile.get_by_role("region",name="Daily free content tools")
                        expect(creators.locator('a[href="/free-tools/banner-prompts"]')).to_be_visible()
                        expect(creators.locator('a[href="/free-tools/video-scripts"]')).to_be_visible()
                        expect(mobile.get_by_role("region",name="Community and partner links")).to_be_visible()
                    if path == "/dashboard":
                        shortcuts = page.get_by_role("navigation", name="Member workspace shortcuts")
                        expect(shortcuts.get_by_role("link", name="Markets", exact=True)).to_be_visible()
                        expect(shortcuts.get_by_role("link", name="Journal", exact=True)).to_be_visible()
                    if path == "/trading-calculators":
                        account = page.get_by_label("Account balance", exact=True)
                        expect(account).to_be_visible()
                        assert account.get_attribute("inputmode") == "decimal"
                        assert account.bounding_box()["height"] >= 44
                        account.fill("10000")
                        page.get_by_label("Risk %", exact=True).fill("1")
                        expect(page.locator(".fx-calculator-result").filter(has_text="Risk budget").locator("p").last).to_have_text("100")
                    if path in CAPTURE:
                        filename = path.strip("/").replace("/", "-") or "home"
                        page.screenshot(path=str(OUT / f"{width}-{filename}.png"), animations="disabled")
                        if path in ("/", "/dashboard"):
                            page.wait_for_load_state("load",timeout=30000)
                            timing=page.evaluate("""()=>{const n=performance.getEntriesByType("navigation")[0];return {dom:Math.round(n.domContentLoadedEventEnd-n.startTime),load:Math.round(n.loadEventEnd-n.startTime),transfer:n.transferSize}}""")
                            assert timing["dom"]>0 and timing["load"]>=timing["dom"],timing
                            print(f"MOBILE PERF {width}px {path}: {timing}",flush=True)
                            # Trigger lazy image loading normally; restore top before full-page evidence.
                            page.locator("main#main").locator("img:visible").last.scroll_into_view_if_needed() if page.locator("main#main").locator("img:visible").count() else None
                            page.evaluate("window.scrollTo(0,0)")
                            page.screenshot(path=str(OUT / f"{width}-{filename}-full.png"), full_page=True, animations="disabled")
                    print("PASS " + label)
                except Exception as error:
                    failures.append(label + " " + str(error))
                    print("FAIL " + failures[-1])
            context.close()
    browser.close()
if failures:
    raise SystemExit(f"{len(failures)} mobile baseline failures")
