"""Rendered full-site UI regression using the production domain and candidate assets.
No economic data is generated or modified. Baseline is the accepted V2 revision.
"""
import json, os, re, subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

ROOT=Path(__file__).resolve().parents[1]
BASE='de0090c55d3995dbd61fe221cd12ed0555d7ca1d'
URL='https://www.forexbrokerupdates.com/pages/#/economic-calendar'
WIDTHS=[320,360,390,414,768,1024,1280,1366,1440,1920,2560]
ART=ROOT/'calendar-ui-evidence'
ART.mkdir(exist_ok=True)
LIVE=os.environ.get('GITHUB_EVENT_NAME')=='push'
def old(path):
    return subprocess.check_output(['git','show',BASE+':'+path],cwd=ROOT,text=True)
def mount_page(browser,baseline):
    page=browser.new_page(viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur')
    if baseline or not LIVE:
        def asset(route):
            url=route.request.url
            path=url.split('?')[0].split('#')[0]
            if path.endswith('/pages/'):
                file='pages/index.html';kind='text/html'
            elif path.endswith('/calendar-api.js'):
                file='pages/calendar-api.js';kind='application/javascript'
            elif path.endswith('/calendar-premium-v3.css'):
                file='pages/calendar-premium-v3.css';kind='text/css'
            else:
                route.continue_();return
            if baseline and file.endswith('calendar-premium-v3.css'):
                route.fulfill(status=404,body='');return
            body=old(file) if baseline else (ROOT/file).read_text(encoding='utf-8')
            route.fulfill(content_type=kind+'; charset=utf-8',body=body)
        page.route(re.compile(r'https://(?:www\.)?forexbrokerupdates\.com/pages/(?:\?.*|calendar-api\.js(?:\?.*)?|calendar-premium-v3\.css(?:\?.*)?)?$'),asset)
    if baseline:
        page.goto(URL,wait_until='domcontentloaded',timeout=45000)
    else:
        with page.expect_response(lambda response: '/api/calendar/forecasts' in response.url and response.request.method=='GET',timeout=45000) as forecast_response:
            page.goto(URL,wait_until='domcontentloaded',timeout=45000)
        forecast=forecast_response.value
        assert forecast.ok
        payload=forecast.json()
        assert payload['status'] in ('success','partial') and len(payload['events'])>0
    page.locator('#fx-calendar .fx-ec-release').first.wait_for(timeout=45000)
    if not baseline:
        page.wait_for_function("() => [...document.querySelectorAll('#fx-calendar .fx-ec-release')].some(row => row.cells[5]?.textContent.trim() && row.cells[5]?.textContent.trim() !== '—')",timeout=45000)
    return page

with sync_playwright() as p:
    browser=p.chromium.launch()
    baseline=mount_page(browser,True)
    for width in WIDTHS:
        baseline.set_viewport_size({'width':width,'height':900})
        baseline.locator('#fx-calendar').scroll_into_view_if_needed()
        baseline.evaluate("window.scrollTo(0,0)")
        baseline.screenshot(path=str(ART/f'before-{width}.png'),animations='disabled')
    baseline.close()
    page=mount_page(browser,False)
    assert page.locator('#fx-calendar .fx-ec-data-status').count()==0
    assert page.get_by_text('Data information & downloads',exact=True).count()==0
    assert page.locator('#fx-calendar [data-source-diagnostics], #fx-calendar [data-archive-source], #fx-calendar [data-observed-release-latency]').count()==0
    assert page.get_by_text('ShowMyTrades',exact=True).count()==0
    expect(page.get_by_text('Data by Narwhal API',exact=True)).to_be_visible()
    expect(page.get_by_text('Data may be delayed. Forecasts are estimates.',exact=False)).to_be_visible()
    for name in ('CSV','JSON','ICS'):
        assert page.get_by_role('button',name='Export authorized ONS '+name,exact=True).count()==0
    assert page.locator('#fx-calendar a[href*="showmytrades.com"]').count()==0
    print('CLEAN_BRANDING candidate and live layout verified',flush=True)

    page.get_by_role('button',name='All events',exact=True).click()
    page.get_by_role('button',name='Today onward',exact=True).click()
    # All dates are not required for screenshots; production defaults remain intact.
    for width in WIDTHS:
        page.set_viewport_size({'width':width,'height':900})
        page.evaluate("window.scrollTo(0,0)")
        row=page.locator('#fx-calendar .fx-ec-release').first
        expect(row).to_be_visible()
        result=page.evaluate("""() => {
          const wrap=document.querySelector('#fx-calendar .fx-native-calendar-scroll');
          const row=document.querySelector('#fx-calendar .fx-ec-release');
          const bounds=wrap.getBoundingClientRect();
          return {width:innerWidth,document:document.documentElement.scrollWidth,table:wrap.scrollWidth,viewport:wrap.clientWidth,header:getComputedStyle(document.querySelector('#fx-calendar th')).position,
          values:[...row.cells].slice(4).map(c=>{const b=c.getBoundingClientRect();return b.left>=bounds.left-1&&b.right<=bounds.right+1&&b.width>0}),
          flag:!!row.querySelector('.fx-ec-flag'),timezone:!!document.querySelector('#fx-calendar [aria-label="Calendar timezone"]')};
        }""")
        assert result['document']<=width+1,result
        assert result['table']<=result['viewport']+1,result
        assert all(result['values']) and result['flag'] and result['timezone'],result
        if width>=768: assert result['header']=='sticky',result
        page.screenshot(path=str(ART/f'after-{width}.png'),animations='disabled')
        page.locator('#fx-calendar .fx-native-calendar-scroll').scroll_into_view_if_needed()
        page.evaluate("document.querySelector('#fx-calendar .fx-native-calendar-scroll').scrollIntoView({block:'start'})")
        page.screenshot(path=str(ART/f'after-table-{width}.png'),animations='disabled')
        print('V3_VIEWPORT '+json.dumps(result),flush=True)
        if width<768:
            row.locator('.fx-ec-event-button').click()
            expect(page.locator('#fx-calendar dialog[open]')).to_be_visible()
            page.locator('#fx-calendar dialog[open]').get_by_role('button',name='Close',exact=True).click()
    page.set_viewport_size({'width':1440,'height':900})
    for label,value in [('Today','today'),('Tomorrow','tomorrow'),('This week','week'),('Next week','next-week'),('Last week','last-week'),('Yesterday','yesterday'),('Today onward','forward')]:
        page.get_by_role('button',name=label,exact=True).click()
        expect(page.get_by_label('Calendar date range')).to_have_value(value)
        expect(page.get_by_role('button',name=label,exact=True)).to_have_attribute('aria-pressed','true')
    page.get_by_role('button',name='Search Events',exact=True).click()
    search=page.get_by_label('Search economic events')
    expect(search).to_be_focused()
    search.fill('zzzz-no-matching-economic-event')
    expect(page.locator('#fx-calendar .fx-ec-release')).to_have_count(0)
    chip=page.locator('#fx-calendar .fx-ec-active-filters').get_by_role('button',name=re.compile('Search:'))
    assert chip.evaluate("""e=>{const r=e.getBoundingClientRect();const hit=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);return hit===e||e.contains(hit)}"""),'Search chip obstructed'
    page.locator('#fx-calendar .fx-ec-active-filters').get_by_role('button',name=re.compile('Search:')).click()
    expect(search).to_have_value('')
    expect(page.locator('#fx-calendar .fx-ec-release').first).to_be_visible()
    page.locator('#fx-calendar .fx-ec-more summary').click()
    page.get_by_role('button',name='Up Next',exact=True).click()
    expect(page.locator('#fx-calendar .fx-ec-next')).to_have_count(1)
    expect(page.locator('#fx-calendar .fx-ec-next .fx-ec-event-button')).to_be_focused()
    page.get_by_label('Calendar timezone').select_option('UTC')
    expect(page.get_by_label('Calendar timezone')).to_have_value('UTC')
    page.get_by_label('Calendar timezone').select_option('Asia/Kuala_Lumpur')
    # Verify all existing date controls, including the existing desktop custom range.
    page.locator('#fx-calendar .fx-ec-more summary').click()
    page.get_by_label('Calendar date range').select_option('custom')
    expect(page.get_by_label('From date')).to_be_visible()
    expect(page.get_by_label('To date')).to_be_visible()
    page.get_by_label('Calendar date range').select_option('all')
    page.locator('#fx-calendar .fx-ec-more summary').click()
    # Desktop-only filter panel. The parked mobile/category panel is not altered.
    button=page.get_by_role('button',name=re.compile(r'^Filter(?: \(\d+\))?$'))
    button.click()
    dialog=page.get_by_role('dialog',name='Desktop calendar filters')
    expect(dialog).to_be_visible()
    impact=dialog.locator('fieldset').nth(0)
    currency=dialog.locator('fieldset').nth(1)
    assert currency.get_by_role('checkbox').count()==9
    assert impact.get_by_role('checkbox').count()==4
    impact.get_by_role('button',name='None',exact=True).click()
    impact.get_by_label('High',exact=True).check()
    currency.get_by_role('button',name='None',exact=True).click()
    currency.get_by_label('USD',exact=True).check()
    currency.get_by_label('EUR',exact=True).check()
    dialog.get_by_role('button',name='Apply filters',exact=True).click()
    expect(page.locator('#fx-calendar .fx-ec-release').first).to_be_visible()
    assert page.locator('#fx-calendar .fx-ec-release').evaluate_all("(rows)=>rows.every(r=>['USD','EUR'].includes(r.cells[1].querySelector('strong').textContent)&&r.cells[2].textContent.trim()==='High')")
    page.screenshot(path=str(ART/'after-filter-applied.png'),animations='disabled')
    button.click()
    dialog.locator('fieldset').nth(1).get_by_role('button',name='Select all',exact=True).click()
    dialog.get_by_role('button',name='Cancel',exact=True).click()
    button.click()
    expect(dialog.get_by_label('USD',exact=True)).to_be_checked()
    expect(dialog.get_by_label('EUR',exact=True)).to_be_checked()
    expect(dialog.get_by_label('JPY',exact=True)).not_to_be_checked()
    page.screenshot(path=str(ART/'after-filter-panel.png'),animations='disabled')
    dialog.get_by_role('button',name='Cancel',exact=True).click()
    assert page.evaluate("JSON.parse(localStorage.getItem('fx-calendar-desktop-filters-v3')).currencies.join(',')") in ('USD,EUR','EUR,USD')
    page.reload(wait_until='domcontentloaded')
    expect(page.locator('#fx-calendar .fx-ec-release').first).to_be_visible(timeout=45000)
    button.click()
    expect(dialog.get_by_label('USD',exact=True)).to_be_checked()
    expect(dialog.get_by_label('JPY',exact=True)).not_to_be_checked()
    dialog.locator('fieldset').nth(1).get_by_role('button',name='None',exact=True).click()
    dialog.get_by_role('button',name='Apply filters',exact=True).click()
    expect(page.locator('#fx-calendar .fx-ec-release')).to_have_count(0)
    page.get_by_role('button',name='Clear currencies filter',exact=True).click()
    expect(page.locator('#fx-calendar .fx-ec-release').first).to_be_visible()
    button.click()
    dialog.get_by_role('button',name='Reset filters',exact=True).click()
    dialog.get_by_role('button',name='Apply filters',exact=True).click()
    page.get_by_role('button',name='High only',exact=True).click()
    assert page.locator('#fx-calendar .fx-ec-release').evaluate_all("(rows)=>rows.every(r=>r.cells[2].textContent.trim()==='High')")
    page.get_by_role('button',name='Reset',exact=True).click()
    expect(page.get_by_label('Calendar date range')).to_have_value('forward')
    # Table header stays visible within desktop calendar scroll region.
    page.get_by_role('button',name='All events',exact=True).click()
    page.locator('#fx-calendar .fx-native-calendar-scroll').evaluate("(e)=>e.scrollTop=150")
    assert page.locator('#fx-calendar th').first.evaluate("(e)=>Math.abs(e.getBoundingClientRect().top-e.closest('.fx-native-calendar-scroll').getBoundingClientRect().top)<=3")
    print('V3_INTERACTIONS '+json.dumps({'dateShortcuts':7,'timezone':True,'search':True,'upNext':True,'desktopMultiSelect':True,'cancel':True,'none':True,'reset':True,'persistent':True,'sticky':True,'viewports':WIDTHS}),flush=True)
    page.close()
    browser.close()
