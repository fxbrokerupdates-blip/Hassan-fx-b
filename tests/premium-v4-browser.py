"""V4 public acceptance using actual production data; no private account credentials or writes."""
import os, re, json, subprocess, time
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
ART=ROOT/'premium-v4-evidence';ART.mkdir(exist_ok=True)
BASE='cc1bfd3bb3d2067be3309ad01ced70c20c4d2558'
URL='https://www.forexbrokerupdates.com/pages/'
LIVE=os.environ.get('GITHUB_EVENT_NAME')=='push'
WIDTHS=[320,360,390,414,768,1024,1280,1366,1440,1920,2560]
ASSETS={'/pages/':('pages/index.html','text/html'),'/pages/app.js':('pages/app.js','application/javascript'),'/pages/design-system.css':('pages/design-system.css','text/css')}
def make(browser,baseline=False):
    page=browser.new_page(viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur',reduced_motion='reduce')
    if baseline or not LIVE:
        bodies={k:subprocess.check_output(['git','show',BASE+':'+v[0]],cwd=ROOT,text=True) if baseline else (ROOT/v[0]).read_text(encoding='utf-8') for k,v in ASSETS.items()}
        def asset(route):
            url=route.request.url.split('?')[0]
            key=next((k for k in ASSETS if url.endswith(k)),None)
            if not key:route.continue_();return
            route.fulfill(content_type=ASSETS[key][1]+'; charset=utf-8',body=bodies[key])
        page.route(re.compile(r'https://(?:www\.)?forexbrokerupdates\.com/pages/(?:app\.js|design-system\.css)?(?:\?.*)?$'),asset)
    return page
def goto(page,path,selector):
    started=time.perf_counter()
    page.goto(URL+'#'+path,wait_until='domcontentloaded',timeout=45000)
    expect(page.locator(selector).first).to_be_visible(timeout=45000)
    assert not page.get_by_role('heading',name='Unable to open page',exact=True).count(),page.url
    return round((time.perf_counter()-started)*1000)
def directory_ready(page):
    expect(page.locator('#results')).to_have_attribute('aria-busy','false',timeout=45000)
    assert 'unavailable' not in page.locator('#pb-results-count').inner_text().lower()
def snapshot(page,name,width,baseline):
    page.set_viewport_size({'width':width,'height':900})
    page.evaluate('window.scrollTo(0,0)')
    result=page.evaluate("""()=>({width:innerWidth,document:document.documentElement.scrollWidth,body:document.body.scrollWidth,hero:document.querySelector('main .v2-hero,main .bd-hero,main .bp-hero')?.getBoundingClientRect().height||0})""")
    page.screenshot(path=str(ART/f'{"before" if baseline else "after"}-{name}-{width}.png'),animations='disabled')
    print('V4_LAYOUT '+json.dumps({'page':name,'baseline':baseline,**result}),flush=True)
    if result['document']>width+1 or result['body']>width+1:
        diagnostics=page.evaluate("""()=>{const width=innerWidth,measure=()=>({document:document.documentElement.scrollWidth,body:document.body.scrollWidth});const offenders=[...document.querySelectorAll('body *')].filter(e=>e.getClientRects().length).map(e=>{const r=e.getBoundingClientRect();return {tag:e.tagName,id:e.id,classes:typeof e.className==='string'?e.className:'',left:Math.round(r.left),right:Math.round(r.right),width:Math.round(r.width),scroll:e.scrollWidth,client:e.clientWidth,overflow:getComputedStyle(e).overflowX,clip:e.closest('.bd-table-scroll,.bc-table-scroll,.bp-table-scroll,.bp-tabs,#fx-master-ticker')?.className||''}}).filter(x=>x.right>width+1&&!x.clip).sort((a,b)=>b.right-a.right).slice(0,20);const footer=document.querySelector('.hp-footer');const pseudo=footer?{content:getComputedStyle(footer,'::after').content,right:getComputedStyle(footer,'::after').right,width:getComputedStyle(footer,'::after').width}:null;const style=document.createElement('style');style.textContent='.hp-footer::after,.hp-footer::before,body>footer::after,body>footer::before{content:none!important;display:none!important}';document.head.append(style);const withoutFooterDecoration=measure();style.remove();return {offenders,pseudo,withoutFooterDecoration,restored:measure()}}""")
        print('V4_OVERFLOW '+json.dumps({'page':name,'baseline':baseline,'width':width,**diagnostics}),flush=True)
        if diagnostics['withoutFooterDecoration']['document']>width+1:
            trace=page.evaluate("""()=>{const label=e=>e.tagName+'#'+e.id+'.'+(typeof e.className==='string'?e.className.replaceAll(' ','.'):'');const measure=()=>document.documentElement.scrollWidth;const candidates=[...document.querySelectorAll('body *')].filter(e=>e instanceof HTMLElement&&e.getClientRects().length&&getComputedStyle(e).overflowX==='visible'&&e.scrollWidth>e.clientWidth+1).map(e=>({element:label(e),right:Math.round(e.getBoundingClientRect().right),scroll:e.scrollWidth,client:e.clientWidth,position:getComputedStyle(e).position})).slice(0,35);const probes=[];function probe(parent,depth=0){if(depth>9||probes.length>100)return;for(const child of parent.children){if(!(child instanceof HTMLElement)||!child.getClientRects().length)continue;const before=measure(),old=child.style.getPropertyValue('display'),priority=child.style.getPropertyPriority('display');child.style.setProperty('display','none','important');const after=measure();if(old)child.style.setProperty('display',old,priority);else child.style.removeProperty('display');if(after<before){probes.push({element:label(child),before,after,depth});probe(child,depth+1);}}}probe(document.body);return {candidates,probes}}""")
            print('V4_OVERFLOW_TRACE '+json.dumps({'page':name,'baseline':baseline,'width':width,**trace}),flush=True)
    if not baseline:assert result['document']<=width+1 and result['body']<=width+1,result
def inventory(page,baseline):
    measures=[]
    started=time.perf_counter()
    ms=goto(page,'/','.hp-enterprise')
    expect(page.locator('#v2-home-brokers .hp-broker-line').first).to_be_visible(timeout=45000)
    measures.append({'page':'home','shellMs':ms,'dataReadyMs':round((time.perf_counter()-started)*1000)})
    if not baseline:
        expect(page.locator('#hp-broker-finder')).to_be_visible()
        expect(page.locator('#hp-upcoming-high')).to_have_attribute('aria-busy','false',timeout=45000)
        assert page.locator('#v2-home-brokers .hp-broker-line').count()<=4
        assert page.locator('#hp-v4-rated .hp-broker-line').count()<=4
        assert page.locator('#hp-upcoming-high .hp-event').count()<=4
        assert all(x=='High' for x in page.locator('#hp-upcoming-high .hp-event-impact').all_text_contents())
    for w in WIDTHS:snapshot(page,'home',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    started=time.perf_counter()
    ms=goto(page,'/brokers','#results');directory_ready(page)
    measures.append({'page':'directory','shellMs':ms,'dataReadyMs':round((time.perf_counter()-started)*1000)})
    slugs=page.locator('#results [data-broker-card]').evaluate_all('(els)=>els.map(e=>e.dataset.brokerCard)')
    assert len(slugs)>=2,slugs
    for w in WIDTHS:snapshot(page,'directory',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    started=time.perf_counter()
    ms=goto(page,'/brokers/'+slugs[0],'.bp-enterprise');measures.append({'page':'profile','shellMs':ms,'dataReadyMs':round((time.perf_counter()-started)*1000)})
    for w in WIDTHS:snapshot(page,'profile',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    started=time.perf_counter()
    ms=goto(page,'/brokers/compare?selected='+','.join(slugs[:2]),'.bc-table');measures.append({'page':'comparison','shellMs':ms,'dataReadyMs':round((time.perf_counter()-started)*1000)})
    for w in WIDTHS:snapshot(page,'comparison',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    goto(page,'/broker-safety','.rs-enterprise')
    for w in WIDTHS:snapshot(page,'regulation',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    goto(page,'/category/promotions-bonuses','.pm-enterprise')
    expect(page.locator('#pm-count')).not_to_have_text(re.compile('Loading'),timeout=45000)
    for w in WIDTHS:snapshot(page,'promotions',w,baseline)
    page.set_viewport_size({'width':1440,'height':900})
    goto(page,'/brokers?rated=1','#results');directory_ready(page)
    for w in WIDTHS:snapshot(page,'reviews',w,baseline)
    print('V4_TIMINGS '+json.dumps({'baseline':baseline,'observations':measures,'method':'elapsed per route transition to visible data, same live sources, single observations, not Core Web Vitals'}),flush=True)
    return slugs
with sync_playwright() as p:
    b=p.chromium.launch()
    old=make(b,True);inventory(old,True);old.close()
    q=make(b);slugs=inventory(q,False)
    q.set_viewport_size({'width':1440,'height':900})
    goto(q,'/','#hp-broker-finder')
    expect(q.locator('#v2-home-brokers .hp-broker-line').first).to_be_visible(timeout=45000)
    name=q.locator('#v2-home-brokers .hp-broker-info b').first.inner_text()
    q.get_by_label('Broker name',exact=True).fill(name)
    q.get_by_role('button',name='Find brokers',exact=True).click()
    expect(q.locator('#results')).to_be_visible(timeout=45000);directory_ready(q)
    expect(q.locator('#fx-broker-search')).to_have_value(name)
    assert q.locator('#results [data-broker-card]').count()>=1
    q.get_by_role('button',name='Clear all filters',exact=True).click()
    q.locator('#bd-filter-panel details').filter(has=q.get_by_text('More filters',exact=True)).first.locator('summary').click()
    for key in ['bd-jurisdiction','bd-payment']:
        sel=q.locator('#'+key)
        if not sel.is_disabled():
            options=sel.locator('option').all_text_contents()
            assert len(options)>=2
            sel.select_option(index=1)
            expect(q.locator('#bd-active-filters button[data-bd-chip="'+key+'"]')).to_be_visible()
            q.locator('#bd-active-filters button[data-bd-chip="'+key+'"]').click()
            expect(sel).to_have_value('')
    # Plain directory route restores a locally chosen filter across reloads.
    goto(q,'/brokers','#results');directory_ready(q)
    q.locator('#fx-broker-search').fill('zzzz-no-published-broker-987654')
    expect(q.get_by_text('No matching broker profiles',exact=True)).to_be_visible()
    q.reload(wait_until='domcontentloaded');directory_ready(q)
    expect(q.locator('#fx-broker-search')).to_have_value('zzzz-no-published-broker-987654')
    q.get_by_role('button',name='Clear all filters',exact=True).click()
    assert q.locator('#results [data-broker-card]').count()>=2
    # Enumerate published profiles via all directory pages.
    all_slugs=set()
    total=int(re.search(r'\d+',q.locator('#pb-results-count').inner_text()).group())
    while True:
        all_slugs.update(q.locator('#results [data-broker-card]').evaluate_all('(els)=>els.map(e=>e.dataset.brokerCard)'))
        nxt=q.get_by_role('button',name='Next page',exact=True)
        if nxt.is_disabled():break
        nxt.click()
    assert len(all_slugs)==total,(len(all_slugs),total)
    first=q.get_by_role('button',name='First page',exact=True)
    if not first.is_disabled():first.click()
    q.locator('#pb-grid-view').click();expect(q.locator('.bd-cards')).to_be_visible()
    q.locator('#pb-list-view').click();expect(q.locator('.bd-table')).to_be_visible()
    q.locator('[data-select-broker]').nth(0).check();q.locator('[data-select-broker]').nth(1).check()
    q.locator('#pb-compare').click();expect(q.locator('.bc-table')).to_be_visible(timeout=45000)
    expect(q.get_by_text('Recorded jurisdictions',exact=True)).to_be_visible()
    q.locator('#bc-highlight').uncheck();expect(q.locator('[data-comparison]')).to_have_class(re.compile('bc-v4-highlight-off'))
    q.locator('#bc-differences').check();expect(q.locator('#bc-differences')).to_be_checked()
    q.locator('#bc-differences').uncheck();q.locator('#bc-highlight').check()
    q.locator('[data-bc-remove]:visible').first.click();expect(q.locator('#bc-count')).to_contain_text('1 /')
    q.locator('#bc-add').click();q.locator('#bc-add-choice').select_option(index=1);expect(q.locator('.bc-table')).to_be_visible()
    goto(q,'/brokers/'+slugs[0],'.bp-enterprise')
    for key in ['fees','platforms','accounts','regulation','funding','promotions','reviews','sources','overview']:
        tab=q.locator('.bp-tabs [data-pp-tab="'+key+'"]');tab.click();expect(tab).to_have_attribute('aria-pressed','true')
    for slug in sorted(all_slugs):
        goto(q,'/brokers/'+slug,'.bp-enterprise')
        expect(q.locator('.bp-hero h1')).to_be_visible()
        assert q.locator('.bp-tabs [data-pp-tab]').count()>=9
        assert q.locator('.bp-hero a[href^="#/brokers/compare"]').count()>=1
        q.set_viewport_size({'width':320,'height':900})
        assert q.evaluate('document.documentElement.scrollWidth<=innerWidth+1 && document.body.scrollWidth<=innerWidth+1'),slug
        q.set_viewport_size({'width':1440,'height':900})
        print('V4_PROFILE '+slug+' PASS',flush=True)
    goto(q,'/','.hp-enterprise')
    assert q.locator('#nav .fx-nav-primary').count()==7
    assert q.locator('footer a[href="#/economic-calendar"]').count()>=1
    footer_routes=q.locator('footer a[href^="#/"]').evaluate_all('(a)=>[...new Set(a.map(x=>x.getAttribute("href").slice(1)))]')
    for route in footer_routes:
        if route.startswith('/dashboard') or route.startswith('/admin'):continue
        q.goto(URL+'#'+route,wait_until='domcontentloaded',timeout=45000)
        q.wait_for_function("()=>!document.body.classList.contains('route-boot') && !!document.querySelector('main h1,main h2') && !document.querySelector('main .fx-route-loading,main .fx-public-boot')",timeout=45000)
        assert not q.get_by_role('heading',name=re.compile('^(Page not found|Unable to open page)$')).count(),route
        print('V4_FOOTER_ROUTE '+route+' PASS',flush=True)
    goto(q,'/','#hp-broker-finder')
    q.get_by_label('Broker name',exact=True).focus()
    expect(q.get_by_label('Broker name',exact=True)).to_be_focused()
    q.keyboard.press('Tab')
    assert q.evaluate('document.activeElement.closest("#hp-broker-finder")!==null')
    print('V4_PUBLIC_SCOPE '+json.dumps({'profiles':len(all_slugs),'footerRoutes':len(footer_routes),'finderKeyboard':True}),flush=True)
    # Public authentication gate only; no synthetic private roles.
    q.goto(URL+'#/admin/overview',wait_until='domcontentloaded')
    q.wait_for_url(re.compile(r'#/login(?:\?.*)?$'),timeout=30000)
    assert not q.locator('.ws-admin-enterprise').count()
    print('V4_INTERACTIONS '+json.dumps({'finder':True,'persistentFilters':True,'comparison':True,'profileSections':True,'footer':True,'publicAuthGate':True,'widths':WIDTHS,'pageCount':7}),flush=True)
    q.close();b.close()
    for engine in ['firefox','webkit']:
        b=getattr(p,engine).launch();q=make(b)
        goto(q,'/','#hp-broker-finder')
        expect(q.locator('#v2-home-brokers .hp-broker-line').first).to_be_visible(timeout=45000)
        q.set_viewport_size({'width':390,'height':844})
        assert q.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
        q.screenshot(path=str(ART/f'after-{engine}-home-390.png'),animations='disabled')
        print('V4_ENGINE '+engine+' PASS',flush=True);q.close();b.close()
