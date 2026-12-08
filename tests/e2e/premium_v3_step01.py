"""Step 01: actual Chromium captures and targeted design-system assertions."""
import json
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

WIDTHS = (360, 390, 430, 768, 1024, 1280, 1440, 1920, 2560)
ROUTES = ("/", "/brokers", "/markets", "/news", "/calendar", "/tools", "/login")
MODE = os.environ.get("FX_V3_MODE", "after")
OUT = Path(os.environ["FX_V3_ARTIFACTS"]) / MODE
OUT.mkdir(parents=True, exist_ok=True)
failures, records = [], []
with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        page = browser.new_page(viewport={"width": width, "height": 900}, device_scale_factor=1)
        for route in ROUTES:
            slug = route.strip("/") or "home"
            try:
                response = page.goto("http://localhost:3100" + route, wait_until="domcontentloaded", timeout=45000)
                page.locator("body").wait_for()
                page.evaluate("document.fonts.ready")
                result = page.evaluate("""() => ({
                  width: document.documentElement.clientWidth,
                  scrollWidth: Math.max(document.documentElement.scrollWidth, document.body.scrollWidth),
                  navy: getComputedStyle(document.documentElement).getPropertyValue('--fx-v3-navy').trim(),
                  gold: getComputedStyle(document.documentElement).getPropertyValue('--fx-v3-gold').trim(),
                  lang: document.documentElement.lang,
                  main: !!document.querySelector('main, [role=main], #main'),
                  heading: [...document.querySelectorAll('h1')].some(e => e.getClientRects().length),
                  unnamed: [...document.querySelectorAll('button:not([aria-label]):not([aria-labelledby])')].filter(e => e.getClientRects().length && !e.innerText.trim() && !e.title && !e.querySelector('img[alt]:not([alt=""]),svg title')).length
                })""")
                result.update(route=route, viewport=width, status=response.status if response else 0)
                records.append(result)
                page.screenshot(path=str(OUT / f"{width}-{slug}.png"), animations="disabled", timeout=30000)
                if MODE == "after":
                    if result["status"] >= 400 or not result["status"]:
                        failures.append((width, route, "HTTP failure"))
                    if result["scrollWidth"] > result["width"] + 2:
                        failures.append((width, route, "page overflow", result["scrollWidth"]))
                    if result["navy"].lower() != "#101e35" or result["gold"].lower() != "#c6a15b":
                        failures.append((width, route, "tokens absent"))
                    if not result["lang"]:
                        failures.append((width, route, "missing document language"))
                    if result["unnamed"]:
                        failures.append((width, route, "potential unnamed buttons", result["unnamed"]))
            except Exception as exc:
                failures.append((width, route, str(exc)))
        page.close()
    browser.close()
(OUT / "results.json").write_text(json.dumps({"records": records, "failures": failures}, indent=2))
print(json.dumps({"mode": MODE, "captures": len(records), "failures": failures}))
if failures:
    raise SystemExit(1)
