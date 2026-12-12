"""Browser acceptance for generated original reports; no JavaScript required."""
import json, os, pathlib, threading, time, subprocess
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from playwright.sync_api import sync_playwright, expect
from urllib.parse import urlparse
rows=json.loads(pathlib.Path('seo/news-public-articles.json').read_text())
premerge=os.environ.get("GITHUB_EVENT_NAME")=="pull_request"
if premerge:
    event=json.loads(pathlib.Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    base_sha=event["pull_request"]["base"]["sha"]
    assert len(base_sha)==40 and all(c in "0123456789abcdef" for c in base_sha)
    base_rows={a["slug"]:a for a in json.loads(subprocess.check_output(["git","show",base_sha+":seo/news-public-articles.json"],text=True))}
else:
    base_rows={a["slug"]:a for a in rows}
server=ThreadingHTTPServer(('127.0.0.1',0),SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever,daemon=True).start()
origin="https://www.forexbrokerupdates.com"
try:
 with sync_playwright() as pw:
    browser=pw.chromium.launch()
    ctx=browser.new_context(java_script_enabled=False)
    page=ctx.new_page()
    for candidate in rows:
        slug=candidate['slug'];canonical=origin+'/news/'+slug+'/'
        for base in [f'http://127.0.0.1:{server.server_port}',origin]:
            is_live=base==origin
            if is_live and slug not in base_rows:continue # new route must pass locally, then live after merge
            a=base_rows[slug] if is_live else candidate
            for attempt in range(6 if is_live else 1):
                r=page.goto(base+'/news/'+slug+'/',wait_until='load',timeout=45000)
                if r and r.status==200 and page.locator('h1').count() and page.locator('h1').inner_text()==a['title'] and page.locator('.topic-graphic img').count():break
                if is_live:time.sleep(5)
            assert r and r.status==200,(slug,base)
            expect(page.locator('h1')).to_have_text(a['title'])
            expect(page.locator('link[rel="canonical"]')).to_have_attribute('href',canonical)
            expected_noindex=a['noindex']
            assert page.locator('meta[name="robots"]').get_attribute('content')==('noindex,follow' if expected_noindex else 'index,follow')
            j=json.loads(page.locator('script[type="application/ld+json"]').text_content())
            assert j['@type']=='NewsArticle' and j['headline']==a['title'] and j['mainEntityOfPage']['@id']==canonical
            assert len(page.locator('article').inner_text())>350
            assert any(urlparse(h).hostname==urlparse(a['original_url']).hostname for h in page.locator('article a').evaluate_all('(els)=>els.map(e=>e.href)'))
            expect(page.locator('.topic-graphic img')).to_be_visible()
            assert page.locator('.topic-graphic img').evaluate('(e)=>e.complete&&e.naturalWidth>0')
            for w in [320,390,768,1024,1440,1920,2560]:
                page.set_viewport_size({"width":w,"height":950})
                assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),(slug,w,base)
            print("ORIGINAL_ARTICLE_BROWSER PASS",slug,"live" if is_live else "candidate",flush=True)
    ctx.close();browser.close()
finally:server.shutdown()
