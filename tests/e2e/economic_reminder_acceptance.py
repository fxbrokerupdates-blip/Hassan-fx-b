"""Actual isolated scheduler endpoint -> notification persistence -> member UI."""
import os,subprocess,json
from urllib.request import Request,urlopen
from playwright.sync_api import sync_playwright,expect
BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
aid=sql("select id from profiles where email='desktop-admin@test.local'")
assert uid and aid
# Restore exact existing settings, not guessed defaults.
old=sql("select json_agg(j) from scheduled_jobs j")
prefs=sql(f"select json_agg(p) from user_preferences p where user_id in ('{uid}','{aid}')")
np=sql(f"select json_agg(p) from notification_preferences p where user_id in ('{uid}','{aid}')")
def literal(s):return "'"+s.replace("'","''")+"'"
def tick():
    sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='notifications_dispatch'")
    req=Request(BASE+"/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
    with urlopen(req,timeout=30) as response:result=json.load(response)
    job=next(x for x in result["ran"] if x["key"]=="notifications_dispatch")
    assert job["ok"] and not job.get("skipped"),job
    return job["details"]
try:
    sql("update scheduled_jobs set enabled=false where key<>'notifications_dispatch'")
    sql(f"update user_preferences set market_categories=array['economic_data'] where user_id in ('{uid}','{aid}');update notification_preferences set trading=(user_id='{uid}') where user_id in ('{uid}','{aid}')")
    assert tick()["economic_reminder_recipients"]>=1
    nid=sql("select id from notifications where title='USD scheduled: Isolated scheduled release fixture'")
    assert nid
    assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{uid}'")=="1"
    assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{aid}'")=="0"
    assert tick()["economic_reminder_recipients"]==0
    assert sql("select count(*) from notifications where title='USD scheduled: Isolated scheduled release fixture'")=="1"
    with sync_playwright() as p:
        browser=p.chromium.launch()
        page=browser.new_page(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
        page.goto(BASE+"/dashboard/notifications")
        reminder=page.get_by_role("button",name="USD scheduled: Isolated scheduled release fixture",exact=True)
        expect(reminder).to_be_visible()
        expect(page.get_by_role("listitem").filter(has=reminder).get_by_text("High-impact schedule reminder:",exact=False)).to_contain_text("no actual result or price signal")
        reminder.click()
        expect(page).to_have_url(BASE+"/dashboard/calendar")
        assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{uid}' and read_at is not null")=="1"
        browser.close()
    print("PASS actual cron dispatch, eligible member persistence, opt-out exclusion, repeat dedupe and notification presentation")
finally:
    sql("delete from notifications where title='USD scheduled: Isolated scheduled release fixture'")
    sql("update scheduled_jobs j set enabled=x.enabled,next_run_at=x.next_run_at,locked_until=x.locked_until,last_run_at=x.last_run_at,last_status=x.last_status,last_error=x.last_error from json_populate_recordset(null::scheduled_jobs,"+literal(old)+"::json) x where j.key=x.key")
    if prefs!="null":sql("update user_preferences p set market_categories=x.market_categories from json_populate_recordset(null::user_preferences,"+literal(prefs)+"::json) x where p.user_id=x.user_id")
    if np!="null":sql("update notification_preferences p set trading=x.trading from json_populate_recordset(null::notification_preferences,"+literal(np)+"::json) x where p.user_id=x.user_id")
