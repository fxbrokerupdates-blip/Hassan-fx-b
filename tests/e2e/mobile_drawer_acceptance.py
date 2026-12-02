"""Isolated mobile drawer and genuine privacy-choice acceptance."""
import os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect

BASE = os.environ.get("FX_DESKTOP_BASE", "http://localhost:3100").rstrip("/")
assert BASE in ("http://localhost:3100", "http://127.0.0.1:3100"), "Loopback only"
STATE = os.environ["FX_DESKTOP_MEMBER_STATE"]
assert Path(STATE).is_file(), "Disposable member session required"
WIDTHS = (320, 360, 375, 390, 414, 430)
failures = []

def guard(route):
    url = urlparse(route.request.url)
    if url.scheme in ("http", "https") and url.hostname not in ("localhost", "127.0.0.1"):
        route.abort()
    else:
        route.continue_()

with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        for home, state, label, news in (("/", None, "Menu", "/news"),
                                        ("/dashboard", STATE, "Member menu", "/dashboard/news?type=all")):
            context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True, has_touch=True,
                                          **({"storage_state": state} if state else {}))
            context.route("**/*", guard)
            page = context.new_page()
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            try:
                response = page.goto(BASE + home, wait_until="domcontentloaded")
                assert response and response.ok
                consent = page.get_by_role("region", name="Privacy choices")
                expect(consent).to_be_visible(timeout=10000)
                assert page.evaluate("localStorage.getItem('fxbu_analytics_consent')") is None
                quick = page.get_by_role("navigation", name="Quick navigation")
                expect(quick.get_by_role("link", name="Home", exact=True)).to_have_attribute("aria-current", "page")
                # Both the banner and quick nav must remain independently clickable.
                assert consent.bounding_box()["y"] + consent.bounding_box()["height"] <= quick.bounding_box()["y"]
                quick.get_by_role("link", name="News", exact=True).click()
                page.wait_for_url(BASE + news)
                expect(quick.get_by_role("link", name="News", exact=True)).to_have_attribute("aria-current", "page")
                expect(consent).to_be_visible()
                assert page.evaluate("localStorage.getItem('fxbu_analytics_consent')") is None
                quick.get_by_role("link", name="Home", exact=True).click()
                page.wait_for_url(BASE + home)
                trigger = page.get_by_role("button", name="Open menu", exact=True)
                trigger.click()
                dialog = page.get_by_role("dialog", name=label, exact=True)
                dialog.wait_for()
                expect(trigger).to_have_attribute("aria-expanded", "true")
                page.wait_for_function("document.body.style.overflow === 'hidden'")
                expect(dialog.get_by_role("button", name="Close menu", exact=True)).to_be_focused()
                for _ in range(50):
                    page.keyboard.press("Tab")
                    assert dialog.evaluate("(el) => el.contains(document.activeElement)"), "Focus escaped drawer"
                page.keyboard.press("Escape")
                dialog.wait_for(state="hidden")
                expect(trigger).to_be_focused()
                page.wait_for_function("document.body.style.overflow !== 'hidden'")
                trigger.click()
                dialog.get_by_role("button", name="Close menu", exact=True).click()
                dialog.wait_for(state="hidden")
                expect(trigger).to_have_attribute("aria-expanded", "false")
                # Exercise both genuine choices on fresh independent contexts at every width.
                choice, value = ("Accept analytics", "granted") if state else ("Essential only", "denied")
                consent.get_by_role("button", name=choice, exact=True).click()
                expect(consent).to_be_hidden()
                assert page.evaluate("localStorage.getItem('fxbu_analytics_consent')") == value
                quick.get_by_role("link", name="News", exact=True).click()
                page.wait_for_url(BASE + news)
                expect(quick.get_by_role("link", name="News", exact=True)).to_have_attribute("aria-current", "page")
                expect(quick.get_by_role("link", name="Home", exact=True)).not_to_have_attribute("aria-current", "page")
                page.reload(wait_until="domcontentloaded")
                expect(quick.get_by_role("link", name="News", exact=True)).to_be_visible()
                assert page.evaluate("localStorage.getItem('fxbu_analytics_consent')") == value
                expect(consent).to_be_hidden()
                # Real touch navigation to profile/account, then search via the drawer.
                quick.get_by_role("link", name="Profile" if state else "Account", exact=True).tap()
                if state:
                    page.wait_for_url("**/dashboard/profile")
                    expect(page.locator("main#main")).to_be_visible()
                else:
                    page.wait_for_url("**/login?**")
                page.goto(BASE + home, wait_until="domcontentloaded")
                expect(trigger).to_be_visible()
                assert trigger.bounding_box()["height"] >= 44
                trigger.tap()
                expect(dialog).to_be_visible()
                search = dialog.get_by_role("textbox", name="Search website" if state else "Search news")
                search.fill("gold")
                search.press("Enter")
                page.wait_for_url("**/search?q=gold")
                expect(page.locator("main#main")).to_be_visible()
                expect(dialog).to_be_hidden()
                assert not errors, errors
                print(f"PASS {width}px {home} pre/post consent, {value}, focus, touch account/profile and drawer search")
            except Exception as error:
                failures.append(f"{width}px {home}: {error}")
                print("FAIL " + failures[-1])
            finally:
                context.close()
    browser.close()
if failures:
    raise SystemExit(f"{len(failures)} mobile navigation failures")
