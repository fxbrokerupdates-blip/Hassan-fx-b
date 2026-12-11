"""Isolated browser regression using synthetic fixtures, not production economic data."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
now = datetime.now(timezone.utc).replace(microsecond=0)
stamp = now.replace(hour=12, minute=0, second=0, microsecond=0) - timedelta(days=1)
def event(id, title, t, status='scheduled'):
    return dict(id=id,title=title,currency='USD',ts=int(t.timestamp()),time=t.isoformat(),impact='high',status=status,confidence='official',actual='2.5%',forecast='2.4%',previous='2.3%')
with sync_playwright() as p:
    browser=p.chromium.launch()
    page=browser.new_page(timezone_id='UTC')
    page.route('https://fx-broker-calendar-api.vercel.app/api/calendar/public',lambda r:r.fulfill(json=dict(schema=1,events=[],generatedAt=now.isoformat(),mode='official-schedule'),headers={'Access-Control-Allow-Origin':'*'}))
    page.route('https://showmytrades.com/api/public/calendar/v1?**',lambda r:r.fulfill(json={'generated_at':now.isoformat(),'server_time':int(now.timestamp()),'events':[event('past','Fixture CPI',stamp),event('tentative','Fixture uncertain',now-timedelta(hours=1),'tentative')]},headers={'Access-Control-Allow-Origin':'*'}))
    page.goto('about:blank')
    page.set_content('<div id="calendar"></div>')
    page.add_script_tag(path=str(Path(__file__).resolve().parents[1]/'pages/calendar-api.js'))
    page.evaluate("FXCalendar.mount(document.querySelector('#calendar'),{country:'all',impact:'all'})")
    page.get_by_label('Calendar timezone').select_option('UTC')
    page.get_by_role('button',name='Yesterday',exact=True).click()
    row=page.get_by_role('row').filter(has_text='Fixture CPI')
    expect(row).to_be_visible(timeout=15000)
    # Secondary forecast values are text, not provider links.
    expect(row.get_by_role('cell').nth(4).locator('span').first).to_have_text('2.5%')
    expect(row.get_by_role('cell').nth(4).get_by_text('Above forecast',exact=True)).to_be_visible()
    expect(row.get_by_role('cell').nth(5).locator('span').first).to_have_text('2.4%')
    expect(row.get_by_role('cell').nth(6)).to_have_text('2.3%')
    expect(row.locator('a[href*="showmytrades.com"]')).to_have_count(0)
    page.get_by_role('button',name='Today',exact=True).click()
    if (now-timedelta(hours=1)).date()!=now.date():
        page.get_by_role('button',name='Yesterday',exact=True).click()
    uncertain=page.get_by_role('row').filter(has_text='Fixture uncertain')
    expect(uncertain).to_be_visible()
    expect(uncertain.get_by_role('cell').nth(4)).to_have_text('—')
    # Reopening must ignore historical date preferences and use device timezone.
    page.evaluate("document.querySelector('#calendar').replaceWith(Object.assign(document.createElement('div'),{id:'calendar'})); FXCalendar.mount(document.querySelector('#calendar'),{country:'all',impact:'all'})")
    expect(page.get_by_label('Calendar date range')).to_have_value('forward')
    expect(page.get_by_role('button',name='Today onward',exact=True)).to_have_attribute('aria-pressed','true')
    page.get_by_role('button',name='Yesterday',exact=True).click()
    page.get_by_text('More options',exact=True).click()
    page.get_by_label('Search economic events').fill('Fixture')
    page.evaluate("FXCalendar.mount.reset(document.querySelector('#calendar'))")
    expect(page.get_by_label('Calendar date range')).to_have_value('forward')
    expect(page.get_by_label('Search economic events')).to_have_value('')
    expect(page.get_by_role('row').filter(has_text='Fixture CPI')).to_have_count(0)

    # Serve the actual script and dated snapshot with a controlled official event fixture.
    root=Path(__file__).resolve().parents[1]
    for width in [1440,390]:
        detail=browser.new_page(viewport={'width':width,'height':900},timezone_id='UTC')
        detail.route('https://calendar-test.example/',lambda r:r.fulfill(content_type='text/html; charset=utf-8',body='<meta charset="utf-8"><div id="calendar"></div><script src="calendar-api.js"></script>'))
        detail.route('https://calendar-test.example/calendar-api.js',lambda r:r.fulfill(content_type='application/javascript; charset=utf-8',body=(root/'pages/calendar-api.js').read_text(encoding='utf-8')))
        detail.route('https://calendar-test.example/calendar-history.json',lambda r:r.fulfill(content_type='application/json',body=(root/'pages/calendar-history.json').read_text()))
        # The UI test event is synthetic; the chart rows are the source-linked official snapshot.
        fixture_time=now.replace(hour=0,minute=0,second=0)
        fixture={'date':fixture_time.date().isoformat(),'utc':fixture_time.isoformat(),'currency':'GBP','name':'GDP — October (month on month)','provider':'ONS','url':'https://www.ons.gov.uk/','impact':'High','actual':{'value':'0.0%','source':'https://www.ons.gov.uk/','metric':'GDP, month on month'}}
        detail.route('https://fx-broker-calendar-api.vercel.app/api/calendar/public',lambda r:r.fulfill(json=dict(schema=1,events=[fixture],generatedAt=now.isoformat(),mode='official-schedule'),headers={'Access-Control-Allow-Origin':'*'}))
        detail.route('https://showmytrades.com/api/public/calendar/v1?**',lambda r:r.fulfill(json={'generated_at':now.isoformat(),'server_time':int(now.timestamp()),'events':[]},headers={'Access-Control-Allow-Origin':'*'}))
        detail.route('https://fx-broker-calendar-api.vercel.app/api/calendar/forecasts',lambda r:r.fulfill(json={'schema':1,'generatedAt':now.isoformat(),'status':'success','events':[]},headers={'Access-Control-Allow-Origin':'*'}))
        detail.goto('https://calendar-test.example/')
        detail.evaluate("FXCalendar.mount(document.querySelector('#calendar'),{country:'all',impact:'all'})")
        detail.get_by_role('button',name='GDP — October (month on month)',exact=True).click(timeout=15000)
        expect(detail.get_by_role('dialog')).to_be_visible()
        expect(detail.get_by_role('heading',name='Release history')).to_be_visible()
        expect(detail.locator('.fx-ec-history-chart')).to_be_visible()
        expect(detail.locator('.fx-ec-history-scroll tbody tr')).to_have_count(3)
        expect(detail.locator('.fx-ec-history-scroll tbody tr').first.get_by_role('cell').nth(2)).to_have_text('0.0%')
        expect(detail.locator('.fx-ec-history-scroll tbody tr').first.get_by_role('cell').nth(3)).to_have_text('—')
        expect(detail.get_by_text('Historical forecast unavailable',exact=False)).to_be_visible()
        detail.get_by_role('button',name='Close',exact=True).click()
        detail.close()
    browser.close()
print('PASS Chromium fixture regression; no production data asserted')
