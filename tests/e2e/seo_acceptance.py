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
    ctx.close();browser.close()
