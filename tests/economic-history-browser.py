"""Economic history candidate browser acceptance against real published data."""
import os
import re
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'economic-history-evidence'
ART.mkdir(exist_ok=True)
BASE = 'https://www.forexbrokerupdates.com'
LIVE = os.environ.get('GITHUB_EVENT_NAME') == 'push'
WIDTHS = [320,360,390,414,768,1024,1280,1366,1440,1920,2560]
ASSETS = {'markets.js':'application/javascript','markets.css':'text/css'}

with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur',reduced_motion='reduce')
    if not LIVE:
        def asset(route):
            name = route.request.url.split('?')[0].rsplit('/',1)[-1]
            route.fulfill(content_type=ASSETS[name]+'; charset=utf-8',body=(ROOT/'pages'/name).read_text(encoding='utf-8'))
        page.route(re.compile(r'https://(?:www\.)?forexbrokerupdates\.com/pages/markets\.(?:js|css)(?:\?.*)?$'),asset)
    page.goto(BASE+'/economic-data/',wait_until='domcontentloaded',timeout=45000)
    history = page.locator('#fx-macro-history')
    expect(history).to_be_visible(timeout=45000)
    expect(history.locator('[data-macro-plot] svg')).to_be_visible(timeout=60000)
    dashboard = page.locator('#fx-macro-dashboard')
    expect(dashboard.locator('tbody tr')).to_have_count(9,timeout=60000)
    dashboard.locator('[data-macro-search]').fill('China')
    expect(dashboard.locator('tbody tr:visible')).to_have_count(1)
    expect(dashboard.locator('tbody tr:visible')).to_contain_text('CNY')
    dashboard.locator('[data-macro-search]').fill('')
    expect(dashboard.locator('tbody tr:visible')).to_have_count(9)
    history.locator('#fx-macro-indicator').select_option('policy_rate')
    expect(history.locator('.fx-macro-trend')).to_contain_text('Previous observation:',timeout=60000)
    expect(history.locator('[data-macro-plot] svg')).to_be_visible(timeout=60000)
    expect(history.locator('[data-macro-scrub]')).to_have_attribute('max',re.compile(r'^[1-9][0-9]+$'))
    history.locator('summary').click()
    expect(history.locator('[data-macro-rows] tr')).to_have_count(50)
    history.locator('[data-macro-next]').click()
    expect(history.locator('[data-macro-page]')).to_contain_text('2 /')
    history.locator('[data-macro-prev]').click()
    expect(history.locator('[data-macro-page]')).to_contain_text('1 /')
    history.locator('summary').click()
    before = int(history.locator('[data-macro-scrub]').get_attribute('max'))
    history.locator('[data-zoom="in"]').click()
    assert int(history.locator('[data-macro-scrub]').get_attribute('max')) < before
    history.locator('[data-zoom="left"]').click()
    history.locator('[data-zoom="reset"]').click()
    assert int(history.locator('[data-macro-scrub]').get_attribute('max')) == before
    history.locator('[data-macro-scrub]').focus()
    history.locator('[data-macro-scrub]').press('Home')
    expect(history.locator('[data-macro-point]')).not_to_be_empty()
    history.locator('#fx-macro-range').select_option('1')
    expect(history.locator('[data-macro-plot] svg')).to_be_visible(timeout=60000)
    assert int(history.locator('[data-macro-scrub]').get_attribute('max')) <= 366
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        sizes=page.evaluate('()=>[innerWidth,document.documentElement.scrollWidth,document.body.scrollWidth]')
        assert max(sizes[1:])<=width+1, sizes
        page.screenshot(path=str(ART/f'economic-history-{width}.png'),animations='disabled',full_page=True)
        print('ECONOMIC_HISTORY_VIEWPORT_PASS',width,flush=True)
    page.goto(BASE+'/central-banks/',wait_until='domcontentloaded',timeout=45000)
    expect(page.locator('#fx-macro-dashboard tbody tr')).to_have_count(9,timeout=60000)
    expect(page.locator('#fx-macro-history [data-macro-plot] svg')).to_be_visible(timeout=60000)
    page.goto(BASE+'/economic-calendar/',wait_until='domcontentloaded',timeout=45000)
    expect(page.get_by_role('heading',name=re.compile('Economic Calendar',re.I)).first).to_be_visible(timeout=60000)
    browser.close()
