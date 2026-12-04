"""Compose bounded contact sheets of actual 1440px isolated browser captures.

No extra browser visits to the app; only locally captured PNGs from desktop_smoke.
Never run against production or upload session/authentication state.
"""
import html
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
from desktop_capture_manifest import validate_artifacts, WIDTHS, REFERENCE_CAPTURES, reference_filename

if os.environ.get("FX_ISOLATED_STACK") != "1":
    raise SystemExit("Desktop review requires the isolated fixture")
root = Path(os.environ["FX_DESKTOP_ARTIFACTS"]).resolve()
files, supplemental = validate_artifacts(root)

with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 1500, "height": 1100}, device_scale_factor=1)
    for label, captures in (("route", files), ("supplemental", supplemental)):
        for start in range(0, len(captures), 9):
            group = captures[start:start+9]
            cards = "".join(
                f'<article><h2>{html.escape(f.stem[5:])}</h2><img src="{html.escape(f.as_uri(), quote=True)}" alt=""></article>'
                for f in group
            )
            source = root / "desktop-review-local.html"
            source.write_text(
                '<!doctype html><html><head><meta charset="utf-8"><style>'
                'body{margin:0;padding:18px;background:#071525;color:#edf4fa;font:16px system-ui}'
                'h1{font-size:23px;margin:0 0 12px}main{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px}'
                'article{min-width:0;border:1px solid #42566b;border-radius:6px;background:#12243a;padding:7px}'
                'h2{font-size:13px;overflow-wrap:anywhere;min-height:32px;margin:0 0 5px}'
                'img{display:block;width:100%;height:auto}</style></head><body>'
                f'<h1>Desktop {label} review • 1440px • {start+1}–{start+len(group)} of {len(captures)}</h1><main>{cards}</main></body></html>',
                encoding="utf-8",
            )
            page.goto(source.as_uri())
            page.evaluate("Promise.all(Array.from(document.images).map(i=>i.decode()))")
            assert page.locator("img").count() == len(group)
            page.screenshot(path=str(root / (f"review-1440-{start//9+1:02d}.jpg" if label == "route" else f"review-1440-supplemental-{start//9+1:02d}.jpg")), full_page=True, type="jpeg", quality=88)
    browser.close()
print(f"PASS: {len(files)} route and {len(supplemental)} supplemental 1440px captures included in review sheets; all {len(WIDTHS)} widths and {len(REFERENCE_CAPTURES)} exact reference captures validated")
