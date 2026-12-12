"""Verify retained official records during browser-only network interruptions.
The real public database and static archive are used; no data is written or mocked.
"""
import os, json
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
URL='https://www.forexbrokerupdates.com/pages/?archive-recovery='+os.environ.get('GITHUB_SHA','manual')+'#/economic-calendar'
DB='https://uunqgrxixpbahftmdigc.supabase.co/rest/v1/fx_calendar_official_archive'
REMOTE='https://raw.githubusercontent.com/fxbrokerupdates-blip/Hassan-fx-b/calendar-official-archive-data/pages/calendar-history.json'
with sync_playwright() as p:
    browser=p.chromium.launch()
    page=browser.new_page(viewport={'width':1440,'height':900},timezone_id='Asia/Kuala_Lumpur')
    if os.environ.get('GITHUB_EVENT_NAME')=='pull_request':
        page.route('**/calendar-api.js*',lambda route:route.fulfill(content_type='application/javascript',body=(ROOT/'pages/calendar-api.js').read_bytes()))
    page.clock.install()
    fail={'database':True,'remote':True}
    def db(route):
        if fail['database']: route.abort('failed')
        else: route.continue_()
    def remote(route):
        if fail['remote']: route.abort('failed')
        else: route.continue_()
    page.route(DB+'**',db)
    page.route(REMOTE+'**',remote)
    page.goto(URL,wait_until='domcontentloaded',timeout=45000)
    page.get_by_role('button',name='All events',exact=True).click(timeout=30000)
    page.locator('#fx-calendar .fx-ec-more summary').click()
    page.get_by_label('Calendar date range').select_option('custom')
    page.get_by_label('From date').fill('2024-02-06')
    page.get_by_label('To date').fill('2024-02-06')
    page.locator('#fx-calendar .fx-ec-more summary').click()
    row=page.locator('#fx-calendar .fx-ec-release').filter(has_text='Cash rate target').first
    stale=page.get_by_text('Historical data may be delayed.',exact=False)
    def retained():
        expect(row).to_be_visible(timeout=30000)
        expect(row.locator('td').nth(4)).to_contain_text('4.35%')
    retained()
    expect(stale).to_be_visible()
    fail['remote']=False
    with page.expect_response(lambda r:r.url.startswith(REMOTE) and r.ok,timeout=30000):
        page.clock.fast_forward(125000)
    retained()
    expect(stale).to_be_visible()
    fail['database']=False
    with page.expect_response(lambda r:r.url.startswith(DB) and r.ok,timeout=30000):
        page.clock.fast_forward(125000)
    retained()
    expect(stale).to_have_count(0,timeout=30000)
    fail['database']=True
    fail['remote']=True
    page.clock.fast_forward(965000)
    expect(stale).to_be_visible(timeout=30000)
    retained()
    fail['database']=False
    fail['remote']=False
    with page.expect_response(lambda r:r.url.startswith(DB) and r.ok,timeout=30000):
        page.clock.fast_forward(125000)
    retained()
    expect(stale).to_have_count(0,timeout=30000)
    assert page.locator('#fx-calendar [data-archive-source], #fx-calendar .fx-ec-data-status').count()==0
    print('ARCHIVE_RECOVERY '+json.dumps({'static':True,'remote':True,'database':True,'cachedOutage':True,'sameTabRecovery':True,'realRetainedValue':'4.35%'}),flush=True)
    browser.close()
