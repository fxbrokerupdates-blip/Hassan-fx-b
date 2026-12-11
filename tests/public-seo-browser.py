"""Verify crawlable public paths and legacy authorization against production-origin data.
Candidate serves only committed static HTML and changed app assets; no private credentials,
role impersonation, account creation, email, or database writes.
"""
import json, os, re
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
MANIFEST=json.loads((ROOT/'seo/public-pages.json').read_text())
ORIGIN=MANIFEST['origin']
LIVE=os.environ.get('GITHUB_EVENT_NAME')=='push'
PAGES=MANIFEST['pages']+[{'route':'/brokers/'+p['slug'],'title':p['name']+' Broker Profile — FX Broker Updates','heading':p['name']+' Broker Profile','profile':p['name']} for p in MANIFEST['profiles']]
PATHS={('/' if p['route']=='/' else p['route']+'/'):('index.html' if p['route']=='/' else p['route'][1:]+'/index.html') for p in PAGES}
PATHS.update({'/sitemap.xml':'sitemap.xml','/robots.txt':'robots.txt','/pages/':'pages/index.html','/pages/index.html':'pages/index.html','/pages/app.js':'pages/app.js'})
def url(route):return ORIGIN+('/' if route=='/' else route+'/')
def context(browser,js=True):
    ctx=browser.new_context(java_script_enabled=js,viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur')
    if not LIVE:
        def route_asset(route):
            target=urlparse(route.request.url)
            if target.path not in PATHS:route.continue_();return
            path=ROOT/PATHS[target.path]
            typ={'html':'text/html','js':'application/javascript','xml':'application/xml','txt':'text/plain'}[path.suffix[1:]]
            route.fulfill(status=200,content_type=typ+'; charset=utf-8',body=path.read_bytes())
        ctx.route(ORIGIN+'/**',route_asset)
    return ctx
def ready(page,p):
    expect(page.locator('#main h1,#main h2').first).to_be_visible(timeout=45000)
    page.wait_for_function("""()=>!document.body.classList.contains('route-boot')&&!document.querySelector('main .seo-public-content,main .fx-public-boot,main .fx-route-loading,main .bp-loading-shell')""",timeout=45000)
    expect(page).to_have_title(p['title'],timeout=45000)
    expect(page.locator('link[rel=canonical]')).to_have_attribute('href',url(p['route']))
    expect(page.locator('meta[name=robots]')).to_have_attribute('content','index,follow')
    assert not page.locator('main h1,main h2').filter(has_text=re.compile(r'^(Page not found|Unable to open page|Account service unavailable|Maintenance)$')).count(),p['route']
    assert not page.locator('.ws-admin-enterprise,.ws-member-enterprise').count()
    if p.get('profile'):
        expect(page.locator('.bp-hero h1')).to_have_text(p['profile'])
        assert page.locator('.bp-tabs [data-pp-tab]').count()>=9
def open_public(page,p):
    response=page.goto(url(p['route']),wait_until='domcontentloaded',timeout=45000)
    assert response and response.status==200,(p['route'],response.status if response else None)
    ready(page,p)
    expect(page).to_have_url(url(p['route']))
with sync_playwright() as pw:
    browser=pw.chromium.launch()
    raw=context(browser,False);q=raw.new_page()
    for p in PAGES:
        response=q.goto(url(p['route']),wait_until='domcontentloaded',timeout=45000)
        assert response and response.status==200,p['route']
        expect(q.locator('main h1')).to_have_text(p['heading'])
        expect(q.locator('link[rel=canonical]')).to_have_attribute('href',url(p['route']))
        expect(q.locator('meta[name=robots]')).to_have_attribute('content','index,follow')
        expect(q).to_have_title(p['title'])
        graph=json.loads(q.locator('script[type="application/ld+json"]').text_content())
        assert graph['@graph'][0]['url']==url(p['route'])
        assert q.locator('main a[href^="/"]').count()>=1 or p['route']=='/'
        assert q.locator('nav#nav a[href="/brokers/"]').count()==1
        print('SEO_RAW '+p['route']+' PASS',flush=True)
    q.goto(ORIGIN+'/sitemap.xml',wait_until='domcontentloaded')
    assert all(url(p['route']) in q.content() for p in PAGES)
    q.goto(ORIGIN+'/robots.txt',wait_until='domcontentloaded')
    assert ORIGIN+'/sitemap.xml' in q.locator('body').inner_text()
    q.goto(ORIGIN+'/pages/',wait_until='domcontentloaded')
    expect(q.locator('meta[name=robots]')).to_have_attribute('content','noindex,nofollow')
    raw.close()
    ctx=context(browser);page=ctx.new_page()
    for p in PAGES:
        open_public(page,p)
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1'),p['route']
        print('SEO_RENDER '+p['route']+' PASS',flush=True)
    home=PAGES[0];open_public(page,home)
    page.locator('#nav .fx-nav-item[data-nav-key="calendar"] a').click()
    expect(page).to_have_url(ORIGIN+'/economic-calendar/')
    ready(page,next(p for p in PAGES if p['route']=='/economic-calendar'))
    page.reload(wait_until='domcontentloaded')
    ready(page,next(p for p in PAGES if p['route']=='/economic-calendar'))
    page.go_back(wait_until='domcontentloaded');expect(page).to_have_url(ORIGIN+'/');ready(page,home)
    page.set_viewport_size({'width':390,'height':844})
    page.get_by_role('button',name='Open navigation',exact=True).click()
    expect(page.locator('#nav')).to_be_visible()
    page.locator('#nav .fx-nav-item[data-nav-key="brokers"] button').click()
    page.locator('#nav').get_by_role('link',name='All Brokers',exact=True).click()
    expect(page).to_have_url(ORIGIN+'/brokers/')
    ready(page,next(p for p in PAGES if p['route']=='/brokers'))
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    page.goto(ORIGIN+'/#/economic-calendar',wait_until='domcontentloaded')
    expect(page).to_have_url(ORIGIN+'/pages/#/economic-calendar')
    expect(page.locator('meta[name=robots]')).to_have_attribute('content','noindex,nofollow')
    for path in ['/#/dashboard','/#/admin/overview','/brokers/#/admin/overview']:
        page.goto(ORIGIN+path,wait_until='domcontentloaded')
        page.wait_for_url(re.compile(re.escape(ORIGIN)+r'/pages/#/login(?:\?.*)?$'),timeout=30000)
        expect(page.locator('meta[name=robots]')).to_have_attribute('content','noindex,nofollow')
        assert not page.locator('.ws-admin-enterprise,.ws-member-enterprise').count()
    print('SEO_BROWSER '+json.dumps({'raw':len(PAGES),'rendered':len(PAGES),'legacyRoutes':True,'anonymousPrivateGate':True,'cleanNavigation':True,'mobile':True,'production':LIVE}),flush=True)
    ctx.close();browser.close()
