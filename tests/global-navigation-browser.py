"""Production-origin navigation acceptance. Candidate overrides only changed UI assets.
No authenticated credentials, payments, mail or database writes are used."""
import json, os, re, subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
ART=ROOT/'navigation-evidence';ART.mkdir(exist_ok=True)
BASE='07b30b53c39e8a248d8e2e8cf2a4dc1b9040a1d1'
URL='https://www.forexbrokerupdates.com/pages/'
LIVE=os.environ.get('GITHUB_EVENT_NAME')=='push'
WIDTHS=[320,360,390,414,768,1024,1280,1366,1440,1920,2560]
KEYS=['home','brokers','news','markets','calendar','data','tools']
LABELS=['Home','Brokers','News','Markets','Economic Calendar','Data','Trading Tools']
ROUTES=['/','/brokers','/brokers/compare','/brokers?rated=1','/broker-safety','/category/promotions-bonuses','/partnerships','/news','/news?market=forex','/news?market=gold','/broker-updates','/news?market=market_analysis','/trading-updates','/markets','/markets/eurusd','/markets/xauusd','/markets/dxy','/markets/btcusd','/forex-heatmap','/economic-calendar','/economic-data','/central-banks','/cot-reports','/market-intelligence','/currency-strength','/currency-correlation','/market-volatility','/trading-tools','/trading-tools/pip','/trading-tools/position-size','/trading-tools/profit','/trading-tools/margin','/trading-tools/currency-converter','/trading-tools/risk-reward','/trading-sessions']
def make_page(browser,baseline=False):
    page=browser.new_page(viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur')
    if baseline or not LIVE:
        def asset(route):
            url=route.request.url.split('?')[0]
            mapping={'/pages/':('pages/index.html','text/html'),'/pages/app.js':('pages/app.js','application/javascript'),'/pages/design-system.css':('pages/design-system.css','text/css')}
            key=next((k for k in mapping if url.endswith(k)),None)
            if not key:route.continue_();return
            path,kind=mapping[key]
            body=subprocess.check_output(['git','show',BASE+':'+path],cwd=ROOT,text=True) if baseline else (ROOT/path).read_text(encoding='utf-8')
            route.fulfill(content_type=kind+'; charset=utf-8',body=body)
        page.route(re.compile(r'https://(?:www\.)?forexbrokerupdates\.com/pages/(?:app\.js|design-system\.css)?(?:\?.*)?$'),asset)
    return page
def ready(page,path=None):
    if path is not None:page.goto(URL+'#'+path,wait_until='domcontentloaded',timeout=45000)
    page.wait_for_function("""()=>!document.body.classList.contains('route-boot')&&!!document.querySelector('main h1,main h2')&&!document.querySelector('main .fx-public-boot,main .fx-route-loading,main .bp-loading-shell')""",timeout=45000)
    assert not page.locator('main').inner_text().startswith('Page not found'),page.url
    assert not page.get_by_role('heading',name='Unable to open page',exact=True).count(),page.url
def item(page,key):return page.locator('#nav .fx-nav-item[data-nav-key="'+key+'"]')
def primary(page,key):return item(page,key).locator('.fx-nav-primary')
def show_menu(page,key):
    if primary(page,key).get_attribute('aria-expanded')!='true':primary(page,key).click()
    expect(item(page,key).locator('.fx-nav-menu')).to_be_visible()
def mobile_open(page):
    page.get_by_role('button',name='Open navigation',exact=True).click()
    expect(page.locator('#nav')).to_be_visible()
def layout(page,width):
    result=page.evaluate("""()=>{const h=document.querySelector('#fx-public-header'),row=h.querySelector('.header');return {width:innerWidth,doc:document.documentElement.scrollWidth,header:row.scrollWidth,client:row.clientWidth,sticky:getComputedStyle(h).position,primary:[...h.querySelectorAll('.fx-nav-primary')].map(x=>x.textContent.trim()),visible:!!h.querySelector('#header-search').getClientRects().length}}""")
    assert result['doc']<=width+1 and result['header']<=result['client']+1,result
    assert result['primary']==LABELS and result['sticky']=='sticky',result
    if width>=1024:
        assert result['visible'],result
        assert page.locator('#nav .fx-nav-primary:visible').count()==7
        assert page.locator('#hp-watchlist').is_visible()
    else:
        assert not page.locator('#nav').is_visible()
        mobile_open(page)
        assert page.locator('#nav .fx-nav-primary:visible').count()==7
        assert page.evaluate("document.body.classList.contains('fx-nav-scroll-lock')")
        show_menu(page,'brokers')
        expect(item(page,'brokers').get_by_role('link',name='Broker Comparison')).to_be_visible()
        page.screenshot(path=str(ART/f'after-drawer-{width}.png'),animations='disabled')
        page.get_by_role('button',name='Close navigation',exact=True).click()
        assert not page.evaluate("document.body.classList.contains('fx-nav-scroll-lock')")
    print('NAV_VIEWPORT '+json.dumps(result),flush=True)
with sync_playwright() as p:
    browser=p.chromium.launch()
    baseline=make_page(browser,True);ready(baseline,'/')
    for width in WIDTHS:
        baseline.set_viewport_size({'width':width,'height':900})
        baseline.screenshot(path=str(ART/f'before-{width}.png'),animations='disabled')
    baseline.close()
    page=make_page(browser);ready(page,'/')
    expect(page.locator('#nav .fx-nav-primary')).to_have_count(7)
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        page.evaluate('window.scrollTo(0,0)')
        layout(page,width)
        page.screenshot(path=str(ART/f'after-{width}.png'),animations='disabled')
    page.set_viewport_size({'width':1440,'height':900})
    for key in ['brokers','news','markets','data','tools']:
        btn=primary(page,key);btn.hover();expect(btn).to_have_attribute('aria-expanded','true')
        menu=item(page,key).locator('.fx-nav-menu')
        menu.locator('a').first.hover();expect(menu).to_be_visible()
        page.screenshot(path=str(ART/f'after-menu-{key}.png'),animations='disabled')
        page.mouse.move(2,200);expect(btn).to_have_attribute('aria-expanded','false')
        btn.click();expect(menu).to_be_visible()
        page.keyboard.press('Escape');expect(menu).not_to_be_visible()
        btn.focus();page.keyboard.press('ArrowDown');expect(menu.locator('a').first).to_be_focused()
        page.keyboard.press('ArrowDown');expect(menu.locator('a').nth(1)).to_be_focused()
        page.keyboard.press('Escape');expect(btn).to_be_focused()
        btn.click();page.locator('header .logo').click();expect(menu).not_to_be_visible()
    show_menu(page,'brokers');show_menu(page,'news')
    expect(item(page,'brokers').locator('.fx-nav-menu')).not_to_be_visible()
    page.keyboard.press('Escape')
    # Every distinct destination is reached through its actual rendered anchor.
    assert set(page.locator('#nav .fx-nav-items a').evaluate_all("(a)=>a.map(x=>x.getAttribute('href').slice(1))"))==set(ROUTES)
    for target in ROUTES:
        anchor=page.locator('#nav .fx-nav-items a').filter(has_text='') # replaced by exact href below
        anchor=page.locator('#nav .fx-nav-items a[href="#'+target+'"]')
        key=anchor.evaluate("(e)=>e.closest('[data-nav-key]').dataset.navKey")
        if not anchor.is_visible():show_menu(page,key)
        anchor.click()
        expect(page).to_have_url(URL+'#'+target,timeout=20000)
        ready(page)
        expect(item(page,key)).to_have_class(re.compile(r'\bis-active\b'))
        expect(anchor).to_have_attribute('aria-current','page')
        if target in ['/brokers','/brokers/compare','/economic-calendar']:
            page.screenshot(path=str(ART/('after-route-'+target.replace('/','-')+'.png')),animations='disabled')
        print('NAV_ROUTE '+json.dumps({'route':target,'title':page.title(),'active':key}),flush=True)
    ready(page,'/brokers/compare')
    page.reload(wait_until='domcontentloaded');ready(page)
    expect(item(page,'brokers')).to_have_class(re.compile(r'\bis-active\b'))
    show_menu(page,'brokers');item(page,'brokers').get_by_role('link',name='Broker Reviews').click();ready(page)
    page.go_back(wait_until='domcontentloaded');expect(page).to_have_url(URL+'#/brokers/compare');ready(page)
    page.go_forward(wait_until='domcontentloaded');expect(page).to_have_url(URL+'#/brokers?rated=1');ready(page)
    ready(page,'/economic-calendar')
    page.evaluate('window.scrollTo(0,500)')
    assert abs(page.locator('#fx-public-header').bounding_box()['y'])<=2
    show_menu(page,'data');expect(item(page,'data').locator('.fx-nav-menu')).to_be_visible();page.keyboard.press('Escape')
    scope=page.locator('#header-search select');scope.select_option('pages')
    page.get_by_label('Search pages',exact=True).fill('Economic Calendar')
    page.locator('#header-search').get_by_role('button',name='Search',exact=True).click()
    expect(page.locator('#hp-search-dialog')).to_be_visible()
    page.locator('#hp-search-dialog').get_by_role('link',name=re.compile('Economic Calendar')).click()
    expect(page.locator('#hp-search-dialog')).not_to_be_visible()
    page.set_viewport_size({'width':390,'height':844});mobile_open(page);show_menu(page,'brokers')
    item(page,'brokers').get_by_role('link',name='Broker Comparison').click()
    expect(page.locator('#nav')).not_to_be_visible();ready(page)
    page.get_by_role('button',name='Open global search').click()
    expect(page.locator('#header-search')).to_be_visible()
    page.keyboard.press('Escape');expect(page.locator('#header-search')).not_to_be_visible()
    page.set_viewport_size({'width':768,'height':360});mobile_open(page);show_menu(page,'tools')
    assert page.locator('#nav').evaluate('(n)=>n.scrollHeight>n.clientHeight')
    item(page,'tools').get_by_role('link',name='Trading Sessions').scroll_into_view_if_needed()
    page.screenshot(path=str(ART/'after-landscape-scroll.png'),animations='disabled')
    page.keyboard.press('Escape');page.keyboard.press('Escape');expect(page.locator('#nav')).not_to_be_visible()
    page.set_viewport_size({'width':1440,'height':900})
    for target,control in [('/login','#member-login-link'),('/signup','#member-signup-link')]:
        page.locator(control).click();expect(page).to_have_url(URL+'#'+target);ready(page)
    ready(page,'/');page.locator('#hp-watchlist').click()
    page.wait_for_url(re.compile(r'#/login(?:\?.*)?$'),timeout=20000)
    assert not page.locator('.ws-admin-enterprise').count()
    assert page.locator('#nav a[href^="#/admin"]').count()==0
    print('NAV_INTERACTIONS '+json.dumps({'routes':len(ROUTES),'widths':WIDTHS,'hover':True,'click':True,'keyboard':True,'active':True,'history':True,'sticky':True,'search':True,'mobile':True,'publicAuthGate':True}),flush=True)
    page.close();browser.close()
    for engine in ['firefox','webkit']:
        b=getattr(p,engine).launch();q=make_page(b);ready(q,'/')
        show_menu(q,'brokers');item(q,'brokers').get_by_role('link',name='Broker Comparison').click();ready(q)
        q.set_viewport_size({'width':390,'height':844});mobile_open(q);show_menu(q,'news')
        expect(item(q,'news').get_by_role('link',name='Latest News')).to_be_visible()
        q.screenshot(path=str(ART/f'after-{engine}-mobile.png'),animations='disabled')
        print('NAV_ENGINE '+engine+' PASS',flush=True);q.close();b.close()
