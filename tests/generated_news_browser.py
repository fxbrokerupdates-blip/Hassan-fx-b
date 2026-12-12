"""Browser acceptance for generated original reports; no JavaScript required."""
import json, os, pathlib, threading, time
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from playwright.sync_api import sync_playwright, expect
from urllib.parse import urlparse
rows=json.loads(pathlib.Path('seo/news-public-articles.json').read_text())
server=ThreadingHTTPServer(('127.0.0.1',0),SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever,daemon=True).start()
origin="https://www.forexbrokerupdates.com"
try:
 with sync_playwright() as pw:
    browser=pw.chromium.launch()
    ctx=browser.new_context(java_script_enabled=False)
    page=ctx.new_page()
    for a in rows:
        slug=a['slug'];canonical=origin+'/news/'+slug+'/'
        for base in [f'http://127.0.0.1:{server.server_port}',origin]:
            is_live=base==origin
            premerge=os.environ.get("GITHUB_EVENT_NAME")=="pull_request"
            for attempt in range(6 if is_live else 1):
                r=page.goto(base+'/news/'+slug+'/',wait_until='load',timeout=45000)
                if r and r.status==200 and page.locator('h1').count() and page.locator('h1').inner_text()==a['title'] and page.locator('.topic-graphic img').count():break
                if is_live:time.sleep(5)
            assert r and r.status==200,(slug,base)
            expect(page.locator('h1')).to_have_text(a['title'])
            expect(page.locator('link[rel="canonical"]')).to_have_attribute('href',canonical)
            expected_noindex=a['noindex'] or (is_live and premerge and slug in ["official-3009d2d943d0257db4f732148a18f6d7","official-6daec47580dc755e6b27a4db9aa50a17","official-ae3fed0155d1fba110c3337d7cc3dc8d","official-e80f21c5a2ca80b1e660c10cf4b5aa1d","official-ff8683bed866e08fcc35f7b9635c5675"])
            assert page.locator('meta[name="robots"]').get_attribute('content')==('noindex,follow' if expected_noindex else 'index,follow')
            j=json.loads(page.locator('script[type="application/ld+json"]').text_content())
            assert j['@type']=='NewsArticle' and j['headline']==a['title'] and j['mainEntityOfPage']['@id']==canonical
            assert len(page.locator('article').inner_text())>350
            assert any(urlparse(h).hostname==urlparse(a['original_url']).hostname for h in page.locator('article a').evaluate_all('(els)=>els.map(e=>e.href)'))
            if True:
                expect(page.locator('.topic-graphic img')).to_be_visible()
                assert page.locator('.topic-graphic img').evaluate('(e)=>e.complete&&e.naturalWidth>0')
            for w in [320,390,768,1024,1440,1920,2560]:
                page.set_viewport_size({"width":w,"height":950})
                assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),(slug,w,base)
            print("ORIGINAL_ARTICLE_BROWSER PASS",slug,"live" if is_live else "candidate",flush=True)
    ctx.close();browser.close()
finally:server.shutdown()
