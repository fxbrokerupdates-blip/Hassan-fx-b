import re
"""Candidate browser acceptance against genuine read-only production news data."""
import pathlib, os
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright,expect
ROOT=pathlib.Path(__file__).resolve().parents[1]
ORIGIN="https://www.forexbrokerupdates.com"
WIDTHS=[320,360,390,414,768,1024,1280,1366,1440,1920,2560]
OUT=ROOT/"news-browser-evidence";OUT.mkdir(exist_ok=True)
with sync_playwright() as pw:
    browser=pw.chromium.launch()
    ctx=browser.new_context(viewport={"width":1440,"height":950},timezone_id="Asia/Kuala_Lumpur")
    def candidate(route):
        path=urlparse(route.request.url).path
        if path=="/news/":route.fulfill(status=200,content_type="text/html; charset=utf-8",body=(ROOT/"news/index.html").read_bytes())
        elif path=="/pages/app.js":route.fulfill(status=200,content_type="application/javascript; charset=utf-8",body=(ROOT/"pages/app.js").read_bytes())
        elif path=="/pages/news-reference.css":route.fulfill(status=200,content_type="text/css; charset=utf-8",body=(ROOT/"pages/news-reference.css").read_bytes())
        elif path=="/pages/markets.js":route.fulfill(status=200,content_type="application/javascript; charset=utf-8",body=(ROOT/"pages/markets.js").read_bytes())
        elif path.startswith("/pages/images/editorial/") and path.endswith(".webp"):
            asset=ROOT/path.lstrip("/")
            if asset.is_file():route.fulfill(status=200,content_type="image/webp",body=asset.read_bytes())
            else:route.abort()
        else:route.continue_()
    if not os.environ.get("NEWS_PRODUCTION"):
        before=ctx.new_page()
        before.goto(ORIGIN+"/news/",wait_until="domcontentloaded",timeout=60000)
        expect(before.locator(".fxv5-workspace")).to_be_visible(timeout=60000)
        before.locator(".fxv5-workspace").get_by_role("button",name="Pro Terminal",exact=True).click()
        expect(before.locator("#fx-news-live .fxnl-status")).to_contain_text("latest published",timeout=60000)
        before.evaluate("localStorage.removeItem('fx-news-workspace-v5')")
        for w in WIDTHS:
            before.set_viewport_size({"width":w,"height":950})
            before.wait_for_timeout(200)
            before.screenshot(path=str(OUT/f"before-news-{w}.png"))
        before.close()
        ctx.route(ORIGIN+"/**",candidate)
    ctx.add_init_script("""window.__newsSpeech=[];const speech={getVoices:()=>[],addEventListener:()=>{},removeEventListener:()=>{},speak:u=>{window.__newsSpeech.push({text:u.text,volume:u.volume,rate:u.rate});},cancel:()=>{},pause:()=>{window.__newsPaused=true},resume:()=>{window.__newsPaused=false}};Object.defineProperty(window,'speechSynthesis',{value:speech,configurable:true});""")
    page=ctx.new_page()
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.goto(ORIGIN+"/news/",wait_until="domcontentloaded",timeout=60000)
    terminal=page.locator("#fx-news-live")
    workspace=page.locator(".fxv5-workspace")
    expect(workspace).to_be_visible(timeout=60000)
    owner_classic=page.locator(".fxclassic").count()>0
    assert owner_classic or os.environ.get("NEWS_PRODUCTION"),"Candidate missing owner-approved Classic UI"
    if owner_classic:
        expect(workspace.get_by_role("button",name="Classic News",exact=True)).to_have_attribute("aria-pressed","true",timeout=60000)
        classic=page.locator(".fxclassic")
        expect(classic).to_be_visible()
        expect(classic.locator(".fxc-feature h2 a")).to_be_visible(timeout=60000)
        expect(terminal).to_be_hidden()
        assert classic.locator(".fxc-headline a").count()>0
        assert classic.locator(".fxc-card").count()>0
        for w in WIDTHS:
            page.set_viewport_size({"width":w,"height":950})
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),("Classic",w)
            page.screenshot(path=str(OUT/f"owner-classic-{w}.png"))
        for width,height in [(1536,1024),(1920,1080),(390,844)]:
            page.set_viewport_size({"width":width,"height":height})
            page.screenshot(path=str(OUT/f"reference-classic-{width}x{height}.png"))
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),(width,height)
        if not os.environ.get("NEWS_PRODUCTION"):
            expect(classic.locator(".fxc-feature-art img")).to_be_visible(timeout=45000)
            expect(classic.locator(".fxc-feature .nd-photo-credit")).to_be_visible()
            expect(classic.locator(".fxc-feature-art img")).to_have_attribute("src",re.compile(r"^/pages/images/editorial/[a-z]+-960\.webp$"))
            assert classic.locator(".fxc-feature-art img").evaluate("(e)=>e.complete && e.naturalWidth>0"),"Licensed local WebP photograph must actually load"
        page.set_viewport_size({"width":1440,"height":950})
        assert classic.locator(".fxc-feature").bounding_box()["x"]<classic.locator(".fxc-latest").bounding_box()["x"]<classic.locator(".fxc-sidebar").bounding_box()["x"]
        bookmark=classic.locator("[data-fxc-save]").first
        slug=bookmark.get_attribute("data-fxc-save")
        bookmark.click()
        expect(bookmark).to_have_attribute("aria-pressed","true")
        assert slug in page.evaluate("JSON.parse(localStorage.getItem('fx-public-news-bookmarks'))")
        bookmark.click()
        expect(bookmark).to_have_attribute("aria-pressed","false")
        classic.get_by_role("button",name="Gold",exact=True).click()
        expect(classic.get_by_role("button",name="Gold",exact=True)).to_have_attribute("aria-pressed","true")
        classic.get_by_role("button",name="All News",exact=True).click()
        classic.get_by_role("searchbox").fill("no-results-9a5d-test-only")
        expect(classic.locator(".fxc-feature")).to_contain_text("No published stories match")
        classic.get_by_role("searchbox").fill("")
        expect(classic.locator(".fxc-feature h2 a")).to_be_visible()
        expect(classic.locator(".fxc-calendar-link")).to_have_attribute("href",__import__("re").compile("economic-calendar"))
        workspace.get_by_role("button",name="Dark workspace",exact=True).click()
        assert not page.locator(".nd-reference").evaluate("(el)=>el.classList.contains('fxv5-light')")
        workspace.get_by_role("button",name="Pro Terminal",exact=True).click()
    else:
        workspace.get_by_role("button",name="Pro Terminal",exact=True).click()
    expect(terminal).to_be_visible(timeout=60000)
    print("OWNER_CLASSIC_DEFAULT_CONTROLS_AND_VIEWPORTS PASS",flush=True)
    expect(terminal.locator(".fxnl-status")).to_contain_text("latest published",timeout=60000)
    headlines=terminal.locator(".fxnl-row")
    assert headlines.count()>0,"No genuine published news returned"
    original=headlines.count()
    premium=terminal.locator(".fxnl-tabs").count()>0
    if premium:
        assert terminal.evaluate("(el)=>el.parentElement.querySelector('.nd-layout')!==null"),"Terminal must span the entire news desk"
        if not os.environ.get("NEWS_PRODUCTION"):
            assert page.locator(".nd-reference").evaluate("(el)=>getComputedStyle(el).getPropertyValue('--news-gold').trim().toLowerCase()") in ("#d2b682","#d6bd91")
        expect(terminal.get_by_role("button",name="All News",exact=True)).to_have_attribute("aria-pressed","true")
        terminal.get_by_role("button",name="Forex",exact=True).click()
        expect(terminal.get_by_role("button",name="Forex",exact=True)).to_have_attribute("aria-pressed","true")
        terminal.get_by_role("button",name="All News",exact=True).click()
        assert headlines.count()==original
        terminal.locator(".fxnl-settings summary").first.click()
        terminal.locator(".fxnl-settings summary").nth(1).click()
        assert terminal.locator('.fxnl-row[data-breaking=true]').count()<=original

    terminal.get_by_role("searchbox",name="Search live headlines").fill("no-results-9a5d-test-only")
    expect(terminal.locator(".fxnl-list")).to_contain_text("No published headlines match")
    terminal.get_by_role("searchbox",name="Search live headlines").fill("")
    assert headlines.count()==original
    terminal.get_by_role("combobox",name="News impact").select_option("high")
    assert headlines.count()<=original
    terminal.get_by_role("combobox",name="News impact").select_option("")
    terminal.get_by_role("combobox",name="Currency relevance").select_option("USD")
    assert headlines.count()<=original
    terminal.get_by_role("combobox",name="Currency relevance").select_option("")
    terminal.get_by_role("checkbox",name="Breaking only").check()
    assert headlines.count()<=original
    terminal.get_by_role("checkbox",name="Breaking only").uncheck()
    terminal.get_by_role("button",name="Pause",exact=True).click()
    expect(terminal.get_by_role("button",name="Resume",exact=True)).to_be_visible()
    terminal.get_by_role("button",name="Resume",exact=True).click()
    expect(terminal.locator(".fxnl-status")).to_contain_text("latest published",timeout=60000)
    terminal.get_by_role("button",name="Compact",exact=True).click()
    expect(terminal).to_have_class("fxnl-compact")
    terminal.get_by_role("button",name="Compact",exact=True).click()
    audio=terminal.locator('[data-fxnl="audio"]')
    if audio.is_enabled():
        expect(audio).to_have_attribute("aria-pressed","false")
        audio.click()
        expect(audio).to_have_attribute("aria-pressed","true")
        terminal.get_by_role("button",name="Read latest",exact=True).click()
        assert page.evaluate("window.__newsSpeech.length") == 1
        assert page.evaluate("window.__newsSpeech[0].text.length") > 8
        terminal.get_by_role("button",name="Pause audio",exact=True).click()
        assert page.evaluate("window.__newsPaused") is True
        terminal.get_by_role("button",name="Resume audio",exact=True).click()
        assert page.evaluate("window.__newsPaused") is False
        terminal.get_by_role("checkbox",name="In-site alerts").check()
        terminal.get_by_role("checkbox",name="In-site alerts").uncheck()
        audio.click()
        print("NEWS_AUDIO_BROWSER_API PASS (mock speech output; real voice audibility not tested)",flush=True)
    if not os.environ.get("NEWS_PRODUCTION"):
        terminal.get_by_role("checkbox",name="Breaking sound").check()
        terminal.get_by_role("checkbox",name="Breaking sound").uncheck()
        assert "Official headline feed" in terminal.locator(".fxnl-status").inner_text()
        terminal.get_by_role("combobox",name="Headline timezone").select_option("UTC")
        terminal.get_by_role("combobox",name="News impact").select_option("high-medium")
        terminal.get_by_role("combobox",name="Market topic").select_option("central")
        terminal.get_by_role("combobox",name="Market topic").select_option("")
        terminal.get_by_role("combobox",name="News impact").select_option("")
        terminal.get_by_role("button",name="Light mode").click()
        expect(terminal).to_have_class("fxnl-light")
        terminal.get_by_role("button",name="Dark mode").click()
        terminal.get_by_role("button",name="Load older headlines").click()
        expect(terminal.locator('[data-fxnl="older"]')).to_contain_text("Loaded available history",timeout=60000)
        assert page.evaluate("JSON.parse(localStorage.getItem('fx-news-terminal-v2')).zone")=="UTC"
        assert terminal.locator(".fxnl-row time").first.get_attribute("datetime")
    if premium:
        terminal.locator(".fxnl-settings summary").first.click()
        terminal.locator(".fxnl-settings summary").nth(1).click()
    for w in WIDTHS:
        page.set_viewport_size({"width":w,"height":950})
        page.wait_for_timeout(200)
        assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),f"Page overflow at {w}px"
        assert terminal.evaluate("(el)=>el.scrollWidth<=el.clientWidth+1"),f"Terminal overflow at {w}px"
        page.screenshot(path=str(OUT/f"news-{w}.png"))
        print(f"NEWS_VIEWPORT {w} PASS",flush=True)
    if premium:
        assert not errors,errors
        print("PREMIUM_TERMINAL_LAYOUT_AND_CONTROLS PASS",flush=True)
    print(f"NEWS_LIVE_CONTROLS PASS: {original} genuine published headlines",flush=True)
    if page.locator(".fxv5-workspace").count():
        workspace=page.locator(".fxv5-workspace")
        page.set_viewport_size({"width":1440,"height":950})
        expect(workspace.get_by_role("button",name="Pro Terminal",exact=True)).to_have_attribute("aria-pressed","true")
        assert page.locator(".fxv5-strip .fxv5-quote").count()==8
        if not os.environ.get("NEWS_PRODUCTION"):
            expect(page.locator("#fxv5-provider-strip")).to_be_visible()
        if page.locator("#fxv5-provider-strip").count():
            assert page.locator("#fxv5-provider-strip").get_by_text("Market quotes by TradingView").count()==1
            assert page.locator("#fxv5-provider-strip script").count()>=1 or page.locator("#fxv5-provider-strip iframe").count()>=1
            radar=terminal.locator("[data-v5-calendar]")
            expect(radar).to_contain_text("API snapshot",timeout=45000)
            terminal.get_by_role("button",name="Tomorrow",exact=True).click()
            expect(terminal.get_by_role("button",name="Tomorrow",exact=True)).to_have_attribute("aria-pressed","true")
            terminal.get_by_role("button",name="Next week",exact=True).click()
            expect(terminal.get_by_role("button",name="Next week",exact=True)).to_have_attribute("aria-pressed","true")
            assert radar.locator(".fxv5-radar-event").count()>0
            assert radar.get_by_text("Previous",exact=False).count()>0
            terminal.get_by_role("button",name="Today",exact=True).click()
            assert terminal.locator("[data-v5-impact]").inner_text().strip()
            print("V5_OFFICIAL_RADAR_AND_PROVIDER_WIDGET PASS (widget presence, not verified individual quote values)",flush=True)
        workspace.get_by_role("button",name="Hide filters",exact=True).click()
        expect(terminal.locator(".fxv5-left")).to_be_hidden()
        workspace.get_by_role("button",name="Show filters",exact=True).click()
        workspace.get_by_role("button",name="Hide sidebar",exact=True).click()
        expect(terminal.locator(".fxv5-right")).to_be_hidden()
        workspace.get_by_role("button",name="Show sidebar",exact=True).click()
        workspace.get_by_role("slider",name="Filter panel width").fill("240")
        assert page.evaluate("JSON.parse(localStorage.getItem('fx-news-workspace-v5')).leftWidth")==240
        workspace.get_by_role("button",name="Focus mode").click()
        expect(terminal.locator(".fxv5-left")).to_be_hidden()
        expect(terminal.locator(".fxv5-right")).to_be_hidden()
        workspace.get_by_role("button",name="Focus mode").click()
        workspace.get_by_role("button",name="Intelligence Desk").click()
        expect(terminal.locator(".fxv5-intel-card[data-widget=brief]")).to_be_visible()
        terminal.get_by_role("button",name="Move down Rules-based Market Brief").click()
        assert terminal.locator(".fxv5-intel-card").first.get_attribute("data-widget")=="gold"
        terminal.get_by_text("Customize intelligence panels",exact=True).click()
        terminal.get_by_role("checkbox",name="Gold Intelligence",exact=True).uncheck()
        expect(terminal.locator(".fxv5-intel-card[data-widget=gold]")).to_have_count(0)
        assert "gold" in page.evaluate("JSON.parse(localStorage.getItem('fx-news-workspace-v5')).hidden")
        workspace.get_by_role("button",name="Reset workspace").click()
        if owner_classic:
            expect(workspace.get_by_role("button",name="Classic News",exact=True)).to_have_attribute("aria-pressed","true")
            workspace.get_by_role("button",name="Dark workspace",exact=True).click()
        for mode in ["Classic News","Intelligence Desk","Pro Terminal"]:
            workspace.get_by_role("button",name=mode,exact=True).click()
            for w in WIDTHS:
                page.set_viewport_size({"width":w,"height":950})
                page.wait_for_timeout(120)
                assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),(mode,w)
                page.screenshot(path=str(OUT/f"v5-{mode.lower().replace(' ','-')}-{w}.png"))
            print("V5_MODE_VIEWPORTS PASS",mode,len(WIDTHS),flush=True)
        assert not errors,errors
        for w in [390,1440,2560]:
            page.set_viewport_size({"width":w,"height":950})
            for mode in ["Classic News","Intelligence Desk","Pro Terminal"]:
                workspace.get_by_role("button",name=mode,exact=True).click()
                workspace.get_by_role("button",name="Light workspace",exact=True).click()
                expect(page.locator(".nd-reference")).to_have_class(__import__("re").compile("fxv5-light"))
                page.screenshot(path=str(OUT/f"v5-light-{mode.lower().replace(' ','-')}-{w}.png"))
                workspace.get_by_role("button",name="Dark workspace",exact=True).click()
        workspace.get_by_role("button",name="Pro Terminal",exact=True).click()
        print("V5_WORKSPACE_CONTROLS PASS",flush=True)
    if premium:
        for w in [390,1440]:
            page.set_viewport_size({"width":w,"height":950})
            light=terminal.get_by_role("button",name="Light mode",exact=True)
            if light.count():light.click()
            expect(terminal).to_have_class("fxnl-light")
            page.screenshot(path=str(OUT/f"premium-light-{w}.png"))
            terminal.get_by_role("button",name="Dark mode",exact=True).click()
            page.screenshot(path=str(OUT/f"premium-dark-{w}.png"))
        # Follow an actual reviewed article, not a synthetic fixture.
        article=terminal.locator('.fxnl-row a[href*="/news/"]').first
        href=article.get_attribute("href")
        if href and href.startswith("#/news/"):
            article.click()
            expect(page.locator(".na-reader h1")).to_be_visible(timeout=60000)
            for w in WIDTHS:
                page.set_viewport_size({"width":w,"height":950})
                assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),f"Reader overflow at {w}"
                page.screenshot(path=str(OUT/f"reader-{w}.png"))
            print("NEWS_READER_VIEWPORTS PASS",flush=True)
    ctx.close()
    browser.close()
