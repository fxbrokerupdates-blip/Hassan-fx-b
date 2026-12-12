"""Read-only acceptance of the actual first two canonical original reports."""
from playwright.sync_api import sync_playwright, expect
from urllib.parse import urlparse
import json
BASE="https://www.forexbrokerupdates.com"
PAGES=[
("official-0d243129797917448a461496d031b46a","Fed publishes December meeting economic projections","www.federalreserve.gov"),
("official-d799fcf4ed47b483a18edf67d25f4275","Bank of Canada begins search for next governor","www.bankofcanada.ca"),
]
with sync_playwright() as pw:
    browser=pw.chromium.launch()
    ctx=browser.new_context(java_script_enabled=False)
    page=ctx.new_page()
    for slug,title,host in PAGES:
        url=f"{BASE}/news/{slug}/"
        r=page.goto(url,wait_until="domcontentloaded",timeout=45000)
        assert r and r.status==200
        expect(page.locator("h1")).to_have_text(title)
        expect(page.locator('link[rel="canonical"]')).to_have_attribute("href",url)
        robots=page.locator('meta[name="robots"]').get_attribute("content")
        assert robots in ("noindex,follow","index,follow")
        data=json.loads(page.locator('script[type="application/ld+json"]').text_content())
        assert data["@type"]=="NewsArticle" and data["headline"]==title and data["mainEntityOfPage"]["@id"]==url
        assert len(page.locator("article").inner_text())>400
        assert any(urlparse(h).hostname==host for h in page.locator("article a").evaluate_all("(els)=>els.map(e=>e.href)"))
        assert page.locator("aside a").count()>0
        for w in [320,390,768,1024,1440,1920,2560]:
            page.set_viewport_size({"width":w,"height":950})
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),(slug,w)
        print("NEWS_ARTICLE_LIVE PASS",slug,robots,"7 viewport widths; JavaScript disabled",flush=True)
    ctx.close();browser.close()
