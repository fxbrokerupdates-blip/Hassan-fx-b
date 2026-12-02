"""Source-backed entity research display in a disposable local app.
The broker profile rows are fixtures, not production inventory or licence claims.
"""
import os, subprocess
from playwright.sync_api import sync_playwright, expect

BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
records=[
    ("ic-markets","IC Markets","IC Markets (EU) Ltd","362/18","80418/"),
    ("pepperstone","Pepperstone","Pepperstone EU Limited","388/20","88151/"),
    ("exness","Exness","Exness (Cy) Ltd","178/12","37681/"),
    ("xm","XM","Trading Point Of Financial Instruments Ltd","120/10","37582"),
    ("fp-markets","FP Markets","First Prudential Markets Ltd","371/18","82198/"),
    ("fxpro","FxPro","FXPRO Financial Services Ltd","078/07","37670/"),
    ("etoro","eToro","Etoro (Europe) Ltd","109/10","37683/"),
    ("tickmill","Tickmill","Tickmill Europe Ltd","278/15","74706/"),
    ("swissquote","Swissquote","Swissquote Capital Markets Limited","422/22","93739/"),
    ("plus500","Plus500","Plus500CY Ltd","250/14","40631/"),
    ("capital-com","Capital.com","Capital Com SV Investments Ltd","319/17","42294/"),
    ("admirals","Admirals","Admirals Europe Ltd (ex Admiral Markets Cyprus Ltd)","201/13","37716"),
    ("hfm","HFM","HF Markets (Europe) Ltd","183/12","37662/"),
    ("fxopen","FXOpen","FXOpen EU Ltd","194/13","37576/"),
]
for slug,brand,_,_,_ in records:
    assert sql(f"select count(*) from brokers where slug='{slug}'")=="0"
    sql(f"insert into brokers(slug,name,is_sample) values ('{slug}','{brand}',false)")
with sync_playwright() as p:
    browser=p.chromium.launch()
    page=browser.new_page(viewport={"width":1440,"height":900})
    for slug,brand,entity,licence,entry in records:
        response=page.goto(BASE+"/brokers/"+slug)
        assert response and response.status==200
        section=page.get_by_role("region",name="Official register research")
        expect(section.get_by_role("heading",name=entity,exact=True)).to_be_visible()
        expect(section.get_by_text("CySEC · Cyprus · Licence "+licence,exact=True)).to_be_visible()
        expect(section.get_by_role("link",name="Official regulator entry")).to_have_attribute("href","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/"+entry)
        expect(section.get_by_text("Cached public records may be outdated",exact=False)).to_be_visible()
        expect(page.locator("#broker-regulation").get_by_text("No license information",exact=False)).to_be_visible()
        assert sql(f"select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='{slug}'")=="0"
        if slug=="exness":
            expect(section.get_by_text("do not provide trading services to retail clients",exact=False)).to_be_visible()
    page.goto(BASE+"/broker-regulation?q=078%2F07&jurisdiction=Cyprus")
    research=page.get_by_role("region",name="Cached regulator research")
    expect(research.get_by_role("row").filter(has_text="FXPRO Financial Services Ltd")).to_be_visible()
    expect(research.get_by_role("row").filter(has_text="Exness")).to_have_count(0)
    expect(research.get_by_text("do not establish current authorization",exact=False)).to_be_visible()
    page.goto(BASE+"/broker-regulation?q=078%2F07&jurisdiction=Australia")
    expect(page.get_by_role("region",name="Cached regulator research")).to_have_count(0)
    page.goto(BASE+"/brokers/desktop-profile-fixture")
    expect(page.get_by_role("region",name="Official register research")).to_have_count(0)
    browser.close()
print("PASS exact official register research links and entity restrictions; unknown profiles excluded; database licence status unchanged")
