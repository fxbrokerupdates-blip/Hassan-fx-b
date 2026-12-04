"""Real isolated browser CRUD and concurrent unique-index acceptance. No real offer is published."""
import os, subprocess, concurrent.futures
from datetime import datetime, timedelta, timezone
from playwright.sync_api import sync_playwright, expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
CMD=["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1"]
def sql(q):return subprocess.check_output(CMD+["-c",q],text=True).strip()
broker=sql("select id from brokers where slug='desktop-profile-fixture'")
assert broker
title="Isolated lifecycle promotion fixture"
race="Isolated concurrent promotion fixture"
now=datetime.now(timezone.utc)
def stamp(delta):return (now+delta).strftime("%Y-%m-%dT%H:%M")
def public(page,present):
    page.goto(BASE+"/broker-promotions?q=Isolated%20lifecycle%20promotion%20fixture")
    if present:expect(page.get_by_role("heading",name=title,exact=True)).to_be_visible()
    else:
        expect(page.get_by_role("heading",name=title,exact=True)).to_have_count(0)
        expect(page.get_by_text("No matching verified current offers",exact=True)).to_be_visible()
def save(page,new=False):
    page.get_by_role("button",name="Save",exact=True).click()
    expect(page.get_by_text("Created successfully." if new else "Saved.",exact=True)).to_be_visible(timeout=15000)
try:
    assert sql(f"select count(*) from broker_promotions where title in ('{title}','{race}')")=="0"
    with sync_playwright() as p:
        browser=p.chromium.launch()
        admin=browser.new_page(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900})
        guest=browser.new_page(viewport={"width":1440,"height":900})
        mobile=browser.new_page(viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
        member=browser.new_page(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
        member.goto(BASE+"/admin/r/promotions/new")
        assert member.locator("#f-broker_id").count()==0,"member can access promotion editor"
        admin.goto(BASE+"/admin/r/promotions/new")
        admin.locator("#f-broker_id").select_option(broker)
        admin.locator("#f-title").fill(title)
        admin.locator("#f-description").fill("Synthetic acceptance only.")
        admin.locator("#f-status").select_option("draft")
        save(admin,True)
        pid=sql(f"select id from broker_promotions where title='{title}' and status='draft'")
        assert pid
        edit=BASE+"/admin/r/promotions/"+pid
        public(guest,False)
        admin.goto(edit)
        admin.locator("#f-status").select_option("active")
        admin.get_by_role("button",name="Save",exact=True).click()
        expect(admin.locator("form p[role=alert]").filter(has_text="Active or verified offers require")).to_be_visible()
        assert sql(f"select status from broker_promotions where id='{pid}'")=="draft"
        admin.goto(edit)
        for k,v in {"source_url":"https://www.fca.org.uk/fixture-offer","terms_url":"https://www.fca.org.uk/fixture-terms","starts_at":stamp(timedelta(days=-1)),"ends_at":stamp(timedelta(days=1)),"checked_at":stamp(timedelta(hours=-1)),"legal_entity":"Synthetic entity","eligible_regions":"Synthetic jurisdiction only"}.items():admin.locator("#f-"+k).fill(v)
        admin.locator("#f-is_verified").check()
        admin.locator("#f-public_listing_permitted").check()
        admin.locator("#f-status").select_option("active")
        save(admin)
        assert sql(f"select status from broker_promotions where id='{pid}'")=="active"
        public(guest,True);public(mobile,True)
        for page in (guest,mobile):
            expect(page.get_by_text("Eligibility: Synthetic jurisdiction only",exact=True)).to_be_visible()
            expect(page.get_by_text("Offering entity: Synthetic entity",exact=True)).to_be_visible()
            expect(page.get_by_role("link",name="Official terms",exact=True)).to_have_attribute("href","https://www.fca.org.uk/fixture-terms")
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth+1")
        admin.goto(edit);admin.locator("#f-ends_at").fill(stamp(timedelta(hours=-1)));save(admin)
        public(guest,False)
        admin.goto(edit);admin.locator("#f-ends_at").fill(stamp(timedelta(days=1)));admin.locator("#f-status").select_option("draft");save(admin)
        public(guest,False)
        admin.goto(edit);admin.locator("#f-status").select_option("archived");save(admin)
        assert sql(f"select status from broker_promotions where id='{pid}'")=="archived"
        public(guest,False)
        browser.close()
    print("PASS admin promotion creation, draft, invalid publication rejection, verified publication, desktop/mobile, expiry, disable and archive")
    def attempt(i):
        return subprocess.run(CMD+["-c",f"insert into broker_promotions(broker_id,title,status) values('{broker}','{race}','draft')"],capture_output=True,text=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:results=list(pool.map(attempt,range(6)))
    assert sum(x.returncode==0 for x in results)==1
    assert all(x.returncode==0 or "broker_promotions_open_identity_uidx" in x.stderr for x in results)
    assert sql(f"select count(*) from broker_promotions where title='{race}'")=="1"
    print("PASS six simultaneous database promotion insert attempts, exactly one committed")

    region_titles=["Region MY only","Region multi","Region SG only","Region ambiguous","Region expired","Region draft","Region prohibited"]
    title_list=",".join("'"+x+"'" for x in region_titles)
    assert sql("select count(*) from broker_promotions where title in ("+title_list+")")=="0"
    try:
        sql("""insert into public.broker_promotions(broker_id,title,description,status,is_verified,public_listing_permitted,legal_entity,eligible_regions,source_url,terms_url,checked_at,starts_at,ends_at)
select '"""+broker+"""', title,'Isolated fixture',status,true,permit,entity,regions,'https://www.fca.org.uk/fixture-offer','https://www.fca.org.uk/fixture-terms',now()-interval '1 hour',now()-interval '2 days',now()+expiry
from (values ('Region MY only','active',true,'Entity A','Malaysia',interval '1 day'),('Region multi','active',true,'Entity B','MY; Singapore',interval '1 day'),('Region SG only','active',true,'Entity A','SG',interval '1 day'),('Region ambiguous','active',true,'Entity A','Malaysia except certain clients',interval '1 day'),('Region expired','active',true,'Entity A','MY',interval '-1 day'),('Region draft','draft',true,'Entity A','MY',interval '1 day'),('Region prohibited','active',false,'Entity A','MY',interval '1 day')) v(title,status,permit,entity,regions,expiry);""")
        with sync_playwright() as p:
            browser=p.chromium.launch()
            for width in (1440,390):
                page=browser.new_page(viewport={"width":width,"height":900})
                for country,entity,expected in [("MY","",["Region MY only","Region multi"]),("SG","",["Region multi","Region SG only"]),("US","",[]),("unknown","",[]),("MY","Entity A",["Region MY only"]),("MY","Entity B",["Region multi"]),("MY","Other Entity",[])]:
                    page.goto(BASE+"/broker-promotions")
                    page.get_by_role("textbox",name="Search offers").fill("Region")
                    page.get_by_label("Eligible country").select_option(country)
                    page.get_by_label("Offering legal entity").fill(entity)
                    page.locator("form.fx-research-filter").get_by_role("button",name="Search",exact=True).click()
                    page.wait_for_url("**/broker-promotions?*")
                    for name in region_titles:
                        expect(page.get_by_role("heading",name=name,exact=True)).to_have_count(int(name in expected))
                    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
                page.close()
            browser.close()
        print("PASS actual desktop/mobile country and exact legal-entity filters, multiple regions, ineligible/unknown, expiry, private draft and listing-permission exclusion",flush=True)
    finally:
        sql("delete from broker_promotions where broker_id='"+broker+"' and title in ("+title_list+")")

finally:
    sql(f"delete from broker_promotions where broker_id='{broker}' and title in ('{title}','{race}')")
