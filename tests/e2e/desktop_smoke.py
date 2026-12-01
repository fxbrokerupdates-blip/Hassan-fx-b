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
    "/search?q=gold", "/about", "/contact", "/legal",
)
WIDTHS = (1024, 1280, 1440, 1920)
failures = []

def check(condition, message):
    print(("PASS " if condition else "FAIL ") + message)
    if not condition:
        failures.append(message)

OUT.mkdir(parents=True, exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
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
                if route in ("/contact", "/legal"):
                    current = page.locator(".fx-side-more a[aria-current='page']")
                    check(current.count() == 1 and current.is_visible(),
                          label + " visible active More pages link")
                name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-") or "home"
                page.screenshot(path=str(OUT / f"{width}-{name}.png"), animations="disabled")
            except Exception as exc:
                check(False, label + " " + str(exc))
        context.close()
    browser.close()
print(f"{len(failures)} failed checks; screenshots: {OUT}")
raise SystemExit(1 if failures else 0)
