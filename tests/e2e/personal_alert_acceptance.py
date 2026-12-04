"""Isolated only: actual member preferences, scheduler, concurrent price processing and history."""
import os,subprocess,json,concurrent.futures
from datetime import datetime,timedelta,timezone
from urllib.request import Request,urlopen
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
CMD=["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1"]
def sql(q):return subprocess.check_output(CMD+["-c",q],text=True).strip()
def lit(v):return "'"+v.replace("'","''")+"'"
uid=sql("select id from profiles where email='desktop-member@test.local'")
assert uid
provider="isolated_concurrent_fixture"
rule=None
old=sql("select json_agg(j) from scheduled_jobs j")
old_np=sql(f"select trading::text from notification_preferences where user_id='{uid}'")
assert old_np in ("true","false")
assert sql(f"select count(*) from economic_alert_preferences where user_id='{uid}'")=="0"
assert sql(f"select count(*) from price_alert_providers where provider='{provider}'")=="0"
assert sql("select count(*) from price_alert_latest where symbol='GBPJPY'")=="0"
def tick():
    sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='notifications_dispatch'")
    req=Request(BASE+"/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
    with urlopen(req,timeout=30) as response:result=json.load(response)
    job=next(x for x in result["ran"] if x["key"]=="notifications_dispatch")
    assert job["ok"] and not job.get("skipped"),job
    return job["details"]
try:
    sql(f"update notification_preferences set trading=true where user_id='{uid}';update scheduled_jobs set enabled=false where key<>'notifications_dispatch'")
    with sync_playwright() as p:
        browser=p.chromium.launch()
        page=browser.new_page(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"],viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
        page.goto(BASE+"/dashboard/calendar")
        page.get_by_text("Manage reminder preferences",exact=True).click()
        page.locator("input[name=enabled]").check()
        page.locator("input[name=currencies][value=USD]").check()
        page.locator("input[name=currencies][value=EUR]").uncheck()
        page.locator("input[name=impacts][value=High]").uncheck()
        page.locator("input[name=impacts][value=Medium]").check()
        # Select via the exact input value, avoiding any dependence on visible event ordering.
        event=page.locator("input[name=event_keys][value*='Isolated personal release fixture']")
        expect(event).to_have_count(1);event.check()
        for lead in ("15","30","60"):
            if lead!="15":
                page.goto(BASE+"/dashboard/calendar")
                page.get_by_text("Manage reminder preferences",exact=True).click()
                expect(page.locator("input[name=event_keys][value*='Isolated personal release fixture']")).to_be_checked()
            page.locator("select[name=lead_minutes]").select_option(lead)
            page.get_by_role("button",name="Save reminder preferences",exact=True).click()
            expect(page.get_by_text("Reminder preferences saved.",exact=True)).to_be_visible(timeout=15000)
            stored=sql(f"select lead_minutes from economic_alert_preferences where user_id='{uid}'")
            assert stored==lead, f"expected timing {lead}, stored {stored}"
            print(f"PASS persisted {lead}-minute preference",flush=True)
        assert sql(f"select enabled and currencies=array['USD'] and impacts=array['Medium'] and cardinality(event_keys)=1 from economic_alert_preferences where user_id='{uid}'")=="t"
        first=tick()
        assert first["personal_economic_recipients"]==1,first
        assert tick()["personal_economic_recipients"]==0
        page.goto(BASE+"/dashboard/notifications")
        expect(page.get_by_role("button",name="USD scheduled: Isolated personal release fixture",exact=True)).to_be_visible()
        page.goto(BASE+"/dashboard/calendar")
        page.get_by_text("Manage reminder preferences",exact=True).click()
        page.locator("input[name=enabled]").uncheck()
        page.get_by_role("button",name="Save reminder preferences",exact=True).click()
        expect(page.get_by_text("Reminder preferences saved.",exact=True)).to_be_visible(timeout=15000)
        assert sql(f"select enabled from economic_alert_preferences where user_id='{uid}'")=="f"
        print("PASS mobile personal economic preferences, all three timing options, selected-event persistence, actual cron, member notification and opt-out")
        sql(f"insert into price_alert_providers(provider,enabled,terms_url,max_age_seconds) values('{provider}',true,'https://example.invalid/fixture',120)")
        rule=sql(f"insert into personal_alert_rules(user_id,symbol,direction,threshold) values('{uid}','GBPJPY','above',2) returning id")
        now=datetime.now(timezone.utc)
        baseline=(now-timedelta(seconds=10)).isoformat()
        crossed=(now-timedelta(seconds=5)).isoformat()
        assert sql(f"set role service_role;select process_price_alert_observation('{provider}','GBPJPY',1,'{baseline}')")=="0"
        def process(_):return sql(f"set role service_role;select process_price_alert_observation('{provider}','GBPJPY',3,'{crossed}')")
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:results=list(pool.map(process,range(8)))
        assert results.count("1")==1 and results.count("0")==7,results
        assert sql(f"select count(*) from price_alert_history where rule_id='{rule}'")== "1"
        assert sql(f"select count(*) from user_notifications un join price_alert_history h on h.notification_id=un.notification_id where h.rule_id='{rule}' and un.user_id='{uid}'")=="1"
        page.goto(BASE+"/dashboard/trader")
        history=page.get_by_role("region",name="Triggered price alert history")
        expect(history.get_by_text("GBPJPY above 2",exact=False)).to_be_visible()
        print("PASS eight concurrent database observations, one trigger and one notification, actual mobile alert history")
        browser.close()
finally:
    if rule:
        sql(f"delete from notifications where id in (select notification_id from price_alert_history where rule_id='{rule}');delete from price_alert_history where rule_id='{rule}';delete from personal_alert_rules where id='{rule}'")
    sql(f"delete from price_alert_latest where provider='{provider}';delete from price_alert_providers where provider='{provider}';delete from notifications where dedupe_key like 'personal-economic:{uid}:%' and title='USD scheduled: Isolated personal release fixture';delete from economic_alert_preferences where user_id='{uid}';update notification_preferences set trading={old_np} where user_id='{uid}'")
    sql("update scheduled_jobs j set enabled=x.enabled,next_run_at=x.next_run_at,locked_until=x.locked_until,last_run_at=x.last_run_at,last_status=x.last_status,last_error=x.last_error from json_populate_recordset(null::scheduled_jobs,"+lit(old)+"::json) x where j.key=x.key")
