"""Isolated mobile drawer interaction smoke; requires disposable member state."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

BASE = os.environ.get("FX_DESKTOP_BASE", "http://localhost:3100").rstrip("/")
assert BASE in ("http://localhost:3100", "http://127.0.0.1:3100"), "Loopback only"
STATE = os.environ["FX_DESKTOP_MEMBER_STATE"]
assert Path(STATE).is_file(), "Disposable member session required"
WIDTHS = (320, 360, 375, 390, 414, 430)

with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        for route, state, label in (("/", None, "Menu"), ("/dashboard", STATE, "Member menu")):
            context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True, has_touch=True,
                                          **({"storage_state": state} if state else {}))
            page = context.new_page()
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            response = page.goto(BASE + route, wait_until="domcontentloaded")
            assert response and response.ok
            consent = page.get_by_role("button", name="Essential only", exact=True)
            if consent.is_visible():
                consent.click()
            trigger = page.get_by_role("button", name="Open menu", exact=True)
            trigger.click()
            dialog = page.get_by_role("dialog", name=label, exact=True)
            dialog.wait_for()
            assert trigger.get_attribute("aria-expanded") == "true"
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
            assert trigger.get_attribute("aria-expanded") == "false"
            if state:
                quick = page.get_by_role("navigation", name="Quick navigation")
                expect(quick.get_by_role("link", name="Home", exact=True)).to_have_attribute("aria-current", "page")
                quick.get_by_role("link", name="News", exact=True).click()
                page.wait_for_url("**/dashboard/news?type=all")
                expect(quick.get_by_role("link", name="News", exact=True)).to_have_attribute("aria-current", "page")
                expect(quick.get_by_role("link", name="Home", exact=True)).not_to_have_attribute("aria-current", "page")
            assert not errors, errors
            print(f"PASS {width}px {route} mobile focus, dismissal and scroll restoration")
            context.close()
    browser.close()
