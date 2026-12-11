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
    expect(row.get_by_role('cell').nth(4)).to_have_text('2.5%')
    page.get_by_role('button',name='Today',exact=True).click()
    if (now-timedelta(hours=1)).date()!=now.date():
        page.get_by_role('button',name='Yesterday',exact=True).click()
    uncertain=page.get_by_role('row').filter(has_text='Fixture uncertain')
    expect(uncertain).to_be_visible()
    expect(uncertain.get_by_role('cell').nth(4)).to_have_text('—')
    # Reopening must ignore historical date preferences and use device timezone.
    page.evaluate("localStorage.setItem('fx-native-calendar-preferences-v1', JSON.stringify({range:'last-week',zone:'UTC'}))") if page.url!='about:blank' else None
    page.evaluate("document.querySelector('#calendar').replaceWith(Object.assign(document.createElement('div'),{id:'calendar'})); FXCalendar.mount(document.querySelector('#calendar'),{country:'all',impact:'all'})")
    expect(page.get_by_label('Calendar date range')).to_have_value('forward')
    expect(page.get_by_role('button',name='Today onward',exact=True)).to_have_attribute('aria-pressed','true')
    page.get_by_role('button',name='Yesterday',exact=True).click()
    page.get_by_label('Search economic events').fill('Fixture')
    page.evaluate("FXCalendar.reset(document.querySelector('#calendar'))")
    expect(page.get_by_label('Calendar date range')).to_have_value('forward')
    expect(page.get_by_label('Search economic events')).to_have_value('')
    expect(page.get_by_role('row').filter(has_text='Fixture CPI')).to_have_count(0)
    browser.close()
print('PASS Chromium fixture regression; no production data asserted')
