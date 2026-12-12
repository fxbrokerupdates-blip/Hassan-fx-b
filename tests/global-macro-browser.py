"""Candidate browser acceptance using actual isolated DB observations, not a live deployment."""
import json,re
from pathlib import Path
from urllib.parse import urlparse,parse_qs
from playwright.sync_api import sync_playwright,expect
ROOT=Path(__file__).resolve().parents[1]
D=json.loads((ROOT/'tests/fixtures/global-macro-observed.json').read_text())
WIDTHS=[320,360,390,414,768,1024,1280,1366,1440,1920,2560]
with sync_playwright() as p:
    browser=p.chromium.launch()
    page=browser.new_page(viewport={'width':1440,'height':900})
    def assets(route):
        name=urlparse(route.request.url).path.split('/')[-1]
        route.fulfill(content_type='application/javascript' if name.endswith('.js') else 'text/css',body=(ROOT/'pages'/name).read_text())
    def observed(route):
        u=urlparse(route.request.url)
        q=parse_qs(u.query)
        if u.path.endswith('/macro_global_economies'): rows=D['economies']
        elif u.path.endswith('/macro_global_indicators'): rows=D['indicators']
        else:
            key=q['p_indicator'][0]
            meta=next(x for x in D['indicators'] if x['key']==key)
            rows=[dict(x,frequency=meta['frequency'],unit=meta['unit'],source_series=x.get('source_series') or ('WS_CBPOL/M' if key=='policy_rate' else 'NY.GDP.MKTP.KD.ZG'),series_label=meta['series_label'],rights_url=meta['rights_url'],source_organization=meta['source_organization']) for x in D.get(key,[]) if x['area'] in q['p_areas'][0].split(',') and q['p_start'][0]<=x['period']<=q['p_end'][0]]
            offset=int(q.get('offset',[0])[0]); limit=int(q.get('limit',[250])[0])
            rows=rows[offset:offset+limit]
        route.fulfill(json=rows,headers={'access-control-allow-origin':'*'})
    page.route(re.compile(r'https://(?:www\.)?forexbrokerupdates\.com/pages/markets\.(?:js|css)(?:\?.*)?$'),assets)
    page.route(re.compile(r'.*/rest/v1/(?:macro_global_economies|macro_global_indicators|rpc/macro_global_history)(?:\?.*)?$'),observed)
    page.goto('https://www.forexbrokerupdates.com/economic-data/',wait_until='domcontentloaded',timeout=45000)
    panel=page.locator('#fx-global-macro')
    expect(panel.locator('svg')).to_be_visible(timeout=60000)
    panel.locator('[data-global-area="2"]').select_option('GB')
    panel.locator('[data-global-area="3"]').select_option('JP')
    expect(panel.locator('.fx-global-legend span')).to_have_count(4,timeout=30000)
    panel.locator('[data-global-indicator]').select_option('policy_rate')
    expect(panel.locator('[data-global-status]')).to_contain_text('monthly',timeout=30000)
    expect(panel.locator('[data-global-rows] tr')).to_have_count(25)
    panel.locator('[data-global-next]').click()
    expect(panel.locator('[data-global-page]')).to_contain_text('2 /')
    panel.locator('[data-global-range]').select_option('1')
    expect(panel.locator('[data-global-status]')).to_contain_text('12 reference periods',timeout=30000)
    expect(panel.locator('[data-global-rows] tr')).to_have_count(12)
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        sizes=page.evaluate('()=>[innerWidth,document.documentElement.scrollWidth,document.body.scrollWidth]')
        assert max(sizes[1:])<=width+1,sizes
        print('GLOBAL_MACRO_VIEWPORT_PASS',width,flush=True)
    panel.locator('[data-global-area="0"]').select_option('XM')
    for i in (1,2,3):
        panel.locator('[data-global-area="'+str(i)+'"]').select_option('')
    panel.locator('[data-global-indicator]').select_option('bond_yield_spread')
    expect(panel.locator('[data-global-status]')).to_contain_text('daily',timeout=30000)
    expect(panel.locator('[data-global-status]')).to_contain_text('percentage points')
    expect(panel.locator('[data-global-point]')).to_contain_text('2026-12-10')
    expect(panel.locator('svg')).to_be_visible()
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href',D['indicators'][next(i for i,x in enumerate(D['indicators']) if x['key']=='bond_yield_spread')]['rights_url'])
    panel.locator('[data-global-indicator]').select_option('quarterly_gdp_growth')
    expect(panel.locator('[data-global-status]')).to_contain_text('quarterly',timeout=30000)
    expect(panel.locator('[data-global-status]')).to_contain_text('4 reference periods')
    expect(panel.locator('[data-global-point]')).to_contain_text('2026 Q3')
    expect(panel.locator('[data-global-rows] tr')).to_have_count(4)
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href',next(x['rights_url'] for x in D['indicators'] if x['key']=='quarterly_gdp_growth'))
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        sizes=page.evaluate('()=>[innerWidth,document.documentElement.scrollWidth,document.body.scrollWidth]')
        assert max(sizes[1:])<=width+1,sizes
        print('QUARTERLY_MACRO_VIEWPORT_PASS',width,flush=True)
    panel.locator('[data-global-indicator]').select_option('money_m1')
    expect(panel.locator('[data-global-status]')).to_contain_text('monthly',timeout=30000)
    expect(panel.locator('[data-global-status]')).to_contain_text('12 reference periods')
    expect(panel.locator('[data-global-status]')).to_contain_text('millions of EUR')
    expect(panel.locator('[data-global-point]')).to_contain_text('2026-10')
    expect(panel.locator('[data-global-rows] tr')).to_have_count(12)
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href',next(x['rights_url'] for x in D['indicators'] if x['key']=='money_m1'))
    expect(panel.locator('.fx-market-note').last).to_contain_text('European Central Bank')
    panel.locator('[data-global-area="0"]').select_option('US')
    panel.locator('[data-global-indicator]').select_option('cpi_yoy')
    expect(panel.locator('[data-global-status]')).to_contain_text('monthly',timeout=30000)
    expect(panel.locator('[data-global-point]')).to_contain_text('2026-11')
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href','https://www.bls.gov/opub/copyright-information.htm')
    panel.locator('[data-global-indicator]').select_option('initial_claims')
    expect(panel.locator('[data-global-status]')).to_contain_text('weekly',timeout=30000)
    expect(panel.locator('[data-global-point]')).to_contain_text(next(x['last_period'] for x in D['indicators'] if x['key']=='initial_claims'))
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href','https://oui.doleta.gov/unemploy/claims.asp')
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        sizes=page.evaluate('()=>[innerWidth,document.documentElement.scrollWidth,document.body.scrollWidth]')
        assert max(sizes[1:])<=width+1,sizes
        print('WEEKLY_MACRO_VIEWPORT_PASS',width,flush=True)
    panel.locator('[data-global-area="0"]').select_option('XM')
    panel.locator('[data-global-area="1"]').select_option('DE')
    panel.locator('[data-global-area="2"]').select_option('FR')
    panel.locator('[data-global-area="3"]').select_option('IT')
    panel.locator('[data-global-indicator]').select_option('industrial_production')
    expect(panel.locator('[data-global-status]')).to_contain_text('index 2021=100',timeout=30000)
    expect(panel.locator('.fx-global-legend span')).to_have_count(4)
    expect(panel.locator('[data-global-status]')).to_contain_text('12 reference periods')
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href','https://ec.europa.eu/eurostat/databrowser/view/sts_inpr_m/default/table?lang=en')
    panel.locator('[data-global-indicator]').select_option('house_price_index')
    expect(panel.locator('[data-global-status]')).to_contain_text('index 2015=100',timeout=30000)
    expect(panel.locator('[data-global-status]')).to_contain_text('4 reference periods')
    expect(panel.locator('[data-global-point]')).to_contain_text('2026 Q2')
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        sizes=page.evaluate('()=>[innerWidth,document.documentElement.scrollWidth,document.body.scrollWidth]')
        assert max(sizes[1:])<=width+1,sizes
        print('REGIONAL_MACRO_VIEWPORT_PASS',width,flush=True)
    panel.locator('[data-global-area="0"]').select_option('AU')
    for i in (1,2,3):
        panel.locator('[data-global-area="'+str(i)+'"]').select_option('')
    panel.locator('[data-global-indicator]').select_option('housing_starts')
    expect(panel.locator('[data-global-status]')).to_contain_text('dwellings',timeout=30000)
    expect(panel.locator('[data-global-point]')).to_contain_text('2026 Q2')
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href','https://www.abs.gov.au/website-privacy-copyright-and-disclaimer')
    panel.locator('[data-global-area="0"]').select_option('CA')
    panel.locator('[data-global-indicator]').select_option('fx_reserves')
    expect(panel.locator('[data-global-status]')).to_contain_text('million USD',timeout=30000)
    expect(panel.locator('a',has_text='Source & reuse terms')).to_have_attribute('href','https://www.bankofcanada.ca/terms/')
    unavailable=next(x['key'] for x in D['indicators'] if x['target'] and x['observations']==0)
    panel.locator('[data-global-indicator]').select_option(unavailable)
    expect(panel.locator('[data-global-status]')).to_contain_text('No verified comparable observations')
    browser.close()
