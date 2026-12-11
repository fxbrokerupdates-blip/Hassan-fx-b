"""Actual public SEO routes and metadata on isolated production-mode stack."""
import os,xml.etree.ElementTree as ET,json
from playwright.sync_api import sync_playwright,expect
BASE="http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL")!="http://localhost:54321":
    raise SystemExit("Refusing SEO acceptance outside isolated stack")
NS={"s":"http://www.sitemaps.org/schemas/sitemap/0.9","n":"http://www.google.com/schemas/sitemap-news/0.9"}
with sync_playwright() as p:
    browser=p.chromium.launch()
    ctx=browser.new_context()
    page=ctx.new_page()
    def xml(path):
        response=ctx.request.get(BASE+path)
        assert response.status==200,(path,response.status)
        return ET.fromstring(response.text())
    sitemap=xml("/sitemap.xml")
    news=xml("/news-sitemap.xml")
    paths={e.text for e in sitemap.findall("s:url/s:loc",NS)}
    recent={e.text for e in news.findall("s:url/s:loc",NS)}
    if os.environ.get("FX_SEO_PAGINATION_FIXTURE")=="1":
        expected={BASE+"/news/seo-pagination-"+str(i).zfill(4) for i in range(1,1102)}
        actual=[e.text for e in sitemap.findall("s:url/s:loc",NS) if e.text and "/news/seo-pagination-" in e.text]
        assert len(actual)==1101 and set(actual)==expected,(len(actual),len(expected-set(actual)))
        assert not (expected & recent)
        print("PASS actual capped PostgREST sitemap: all 1101 older published URLs exactly once; none in news sitemap",flush=True)
        all_recent={BASE+"/news/seo-recent-page-"+str(i).zfill(4) for i in range(1,1102)}
        recent_list=[e.text for e in news.findall("s:url/s:loc",NS)]
        assert len(recent_list)==1000 and len(set(recent_list))==1000
        assert all_recent <= paths
        selected=[u for u in recent_list if u in all_recent]
        assert len(selected)>=980 and selected==[BASE+"/news/seo-recent-page-"+str(i).zfill(4) for i in range(1,len(selected)+1)],(len(selected),selected[:3],selected[-3:])
        assert not any("/news/seo-recent-external-" in u for u in paths|recent)
        dates=[e.text for e in news.findall("s:url/n:news/n:publication_date",NS)]
        from datetime import datetime
        parsed=[datetime.fromisoformat(d.replace("Z","+00:00")) for d in dates]
        assert parsed==sorted(parsed,reverse=True)
        print("PASS News sitemap: canonical-first newest 1000 unique entries despite 200-row cap and 250 newer external canonicals",flush=True)
    for slug in ["seo-index-fixture","seo-older-fixture"]:assert BASE+"/news/"+slug in paths
    assert BASE+"/news/seo-index-fixture" in recent
    assert BASE+"/news/seo-older-fixture" not in recent
    for slug in ["seo-draft-fixture","seo-noindex-fixture","seo-sample-fixture","seo-canonical-fixture","seo-future-fixture"]:
        assert BASE+"/news/"+slug not in paths|recent,slug
    assert BASE+"/brokers/desktop-profile-fixture" in paths
    assert all(not x.startswith(BASE+"/dashboard") and not x.startswith(BASE+"/admin") for x in paths)
    title=news.find("s:url[s:loc='"+BASE+"/news/seo-index-fixture']/n:news/n:title",NS)
    assert title is not None and title.text=="SEO & index fixture"
    print("PASS dynamic and Google News sitemap inclusion, noindex/draft/sample/canonical/date exclusion and XML escaping")
    page.goto(BASE+"/news/seo-index-fixture")
    expect(page.locator("link[rel=canonical]")).to_have_attribute("href",BASE+"/news/seo-index-fixture")
    expect(page.locator("meta[property='og:image']").first).to_have_attribute("content",BASE+"/images/logo.png")
    expect(page.locator("meta[name='twitter:image']").first).to_have_attribute("content",BASE+"/images/logo.png")
    data=[json.loads(t) for t in page.locator("script[type='application/ld+json']").all_text_contents()]
    assert any(x.get("@type")=="NewsArticle" and x.get("image")==[BASE+"/images/logo.png"] for x in data)
    page.goto(BASE+"/news/seo-noindex-fixture")
    expect(page.locator("meta[name=robots]")).to_have_attribute("content","noindex, follow")
    page.goto(BASE+"/brokers/desktop-profile-fixture")
    expect(page.locator("link[rel=canonical]")).to_have_attribute("href",BASE+"/brokers/desktop-profile-fixture")
    assert "Desktop Profile Fixture" in page.title()
    expect(page.locator("meta[name=description]")).to_have_attribute("content","Research Desktop Profile Fixture: broker profile, recorded source checks, news and available reviews.")
    for route in ("/login","/signup","/signup/success","/verify-email","/forgot-password","/reset-password","/login/mfa"):
        page.goto(BASE+route)
        expect(page.locator("meta[name=robots]")).to_have_attribute("content","noindex, nofollow")
    robots=ctx.request.get(BASE+"/robots.txt").text()
    assert "Disallow: /admin" in robots and "Disallow: /dashboard" in robots
    assert "Sitemap: "+BASE+"/sitemap.xml" in robots
    print("PASS actual article/broker canonical, social image metadata, JSON-LD, auth noindex and robots rules")
    # Samples still exist in the database; this is suppression, not an empty fixture.
    for route in ("/news","/broker-updates","/trading-updates","/search?q=sample","/free-tools/banner-prompts","/free-tools/video-scripts"):
        response=page.goto(BASE+route,wait_until="domcontentloaded")
        assert response and response.status==200,route
        expect(page.locator('a[href^="/news/sample-"]')).to_have_count(0)
        expect(page.get_by_text("Sample: Gold market update banner",exact=True)).to_have_count(0)
        expect(page.get_by_text("Sample: 40-second gold market update",exact=True)).to_have_count(0)
    for route in ("/news/seo-sample-fixture","/news/sample-northbridge-markets-publishes-quarterly-trading-volume-report","/brokers/atlas-fx"):
        response=ctx.request.get(BASE+route,max_redirects=0)
        assert response.status==404,(route,response.status)
    page.goto(BASE+"/news/launch-isolated-article")
    expect(page.get_by_role("heading",name="Isolated acceptance article")).to_be_visible()
    expect(page.locator('a[href^="/news/sample-"]')).to_have_count(0)
    page.goto(BASE+"/free-tools/banner-prompts")
    expect(page.get_by_text("Isolated acceptance prompt 1",exact=True)).to_be_visible()
    page.goto(BASE+"/free-tools/video-scripts")
    expect(page.get_by_text("Isolated acceptance script 1",exact=True)).to_be_visible()
    page.goto(BASE+"/login")
    expect(page.get_by_role("button",name="Continue with Google")).to_have_count(0)
    response=ctx.request.get(BASE+"/auth/callback?flow=google&code=invalid&nonce=invalid",max_redirects=0)
    assert response.status in (302,303,307,308) and "/login?error=google_unavailable" in response.headers.get("location","")
    print("PASS production-mode sample listing/detail/related suppression, actual isolated content, disabled Google callback")
    ctx.close();browser.close()
