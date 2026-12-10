"""Actual isolated browser regional filtering; dedicated test fixture only."""
import os,subprocess
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
CMD=["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1"]
def sql(q):return subprocess.check_output(CMD+["-c",q],text=True).strip()
assert sql("select count(*) from brokers where slug='regional-offer-browser-fixture'")=="0"
broker=sql("insert into brokers(slug,name,status,is_sample) values('regional-offer-browser-fixture','Regional Offer Browser Fixture','active',false) returning id")
try:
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
                    consent=page.get_by_role("button",name="Essential only",exact=True)
                    if consent.is_visible():consent.click()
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
    sql("delete from brokers where id='"+broker+"' and slug='regional-offer-browser-fixture'")
