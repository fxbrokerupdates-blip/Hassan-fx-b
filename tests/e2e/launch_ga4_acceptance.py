"""Actual isolated browser privacy and member content test. Google is NEVER contacted.
The GA4 request is captured before transport and continued to the real disabled
fixture endpoint; successful Google receipt is not asserted."""
import os, json, subprocess
from playwright.sync_api import sync_playwright, expect
BASE="http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL")!="http://localhost:54321" or os.environ.get("FX_GA4_BROWSER_FIXTURE")!="1":
    raise SystemExit("Refusing launch fixture outside isolated stack")
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-v","ON_ERROR_STOP=1","-h","localhost","-p","55433","-U","postgres","-d","app","-c",q],text=True).strip()
with sync_playwright() as p:
    browser=p.chromium.launch()
    ctx=browser.new_context()
    requests=[]; external=[]
    def capture(route):
        request=route.request
        if request.url==BASE+"/api/analytics/ga4":
            requests.append({"payload":request.post_data_json,"headers":request.all_headers()})
            route.continue_()
        elif "google-analytics.com" in request.url or "googletagmanager.com" in request.url:
            external.append(request.url);route.abort()
        else:route.continue_()
    ctx.route("**/*",capture)
    page=ctx.new_page()
    page.goto(BASE+"/privacy")
    page.wait_for_timeout(1200)
    assert not requests and not external,"GA before consent"
    choice=page.get_by_role("region",name="Privacy choices")
    if choice.is_visible():choice.get_by_role("button",name="Essential only").click()
    ga=page.get_by_role("region",name="Google Analytics preferences")
    expect(ga.get_by_role("button",name="Allow Google Analytics")).to_have_count(0)
    ga.get_by_role("button",name="Allow first-party browser analytics").click()
    expect(ga.get_by_role("button",name="Allow Google Analytics")).to_be_visible()
    page.wait_for_timeout(1000);assert not requests,"first-party choice alone activated GA"
    ga.get_by_role("button",name="Allow Google Analytics").click()
    expect(ga.get_by_role("status")).to_have_text("Google Analytics permitted.")
    page.wait_for_timeout(1000);assert len(requests)==1,requests
    assert requests[0]["payload"]["path"]=="/privacy"
    # Actual client navigation, then query-string-only change (no new event).
    page.evaluate("history.replaceState({}, '', '/privacy?email=secret%40test.invalid&token=secret')")
    page.wait_for_timeout(800);assert len(requests)==1
    page.goto(BASE+"/news/launch-isolated-article?token=secret")
    page.wait_for_timeout(1000);assert len(requests)==2,requests
    assert requests[-1]["payload"]["path"]=="/news"
    page.goto(BASE+"/login?next=/dashboard/trader&email=secret%40test.invalid")
    page.wait_for_timeout(800);assert len(requests)==2,"auth route tracked"
    page.goto(BASE+"/privacy")
    page.wait_for_timeout(800);assert len(requests)==3
    ga=page.get_by_role("region",name="Google Analytics preferences")
    ga.get_by_role("button",name="Reject or withdraw Google Analytics").click()
    page.goto(BASE+"/brokers");page.wait_for_timeout(1000);assert len(requests)==3,"post-withdrawal tracking"
    for item in requests:
        assert set(item["payload"])=={"path","clientId","sessionId","consent"} and item["payload"]["consent"] is True
        assert "secret" not in json.dumps(item["payload"]) and "referer" not in item["headers"] and "cookie" not in item["headers"]
    assert not external
    # Real endpoint explicitly refuses the isolated fixture and cannot transmit to Google.
    response=ctx.request.post(BASE+"/api/analytics/ga4",headers={"Origin":BASE,"Sec-Fetch-Site":"same-origin"},data=requests[0]["payload"])
    assert response.status==503
    print("PASS isolated browser GA consent, rejection, separate acceptance, query suppression, protected routes, withdrawal, payload and disabled real endpoint; no Google delivery")
    ctx.close()
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
    page=member.new_page()
    uid=sql("select id from profiles where email='desktop-member@test.local'")
    sample=sql("select id from news_articles where slug='seo-sample-fixture'")
    real=sql("select id from news_articles where slug='launch-isolated-article'")
    prompt=sql("select id from banner_prompts where is_sample order by id limit 1")
    assert uid and sample and real and prompt
    sql(f"insert into saved_content(user_id,content_type,content_id,title) values ('{uid}','article','{sample}','Synthetic leaked title') on conflict do nothing")
    try:
        page.goto(BASE+"/dashboard")
        expect(page.get_by_text("Synthetic leaked title",exact=True)).to_have_count(0)
        expect(page.get_by_text("Sample: Gold market update banner",exact=True)).to_have_count(0)
        expect(page.locator('a[href^="/news/sample-"]')).to_have_count(0)
        page.goto(BASE+"/dashboard/saved")
        expect(page.get_by_text("Synthetic leaked title",exact=True)).to_have_count(0)
        expect(page.get_by_text("Saved item unavailable",exact=True).first).to_be_visible()
        for kind,ident in (("article",sample),("banner_prompt",prompt)):
            assert member.request.post(BASE+"/api/saved",headers={"Origin":BASE},data={"content_type":kind,"content_id":ident}).status==404
            response=member.request.get(BASE+"/api/ai/sources?kind="+kind)
            assert response.status==200 and all(row["id"]!=ident for row in response.json()["items"])
        response=member.request.post(BASE+"/api/saved",headers={"Origin":BASE},data={"content_type":"article","content_id":real})
        assert response.status==200,response.text()
        page.goto(BASE+"/dashboard/saved")
        expect(page.get_by_role("link",name="Isolated acceptance article",exact=True)).to_be_visible()
        print("PASS member dashboard, legacy sample saved suppression, sample save and AI picker refusal, real saved record preserved")
    finally:
        sql(f"delete from saved_content where user_id='{uid}' and content_id in ('{sample}','{real}')")
        member.close();browser.close()
