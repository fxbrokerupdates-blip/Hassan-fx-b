"""Actual provider chart from built app and sandbox/CSP. No mocked vendor response."""
import os,re
from urllib.parse import urlparse
from pathlib import Path
from chart_visual import wait_painted
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
out=Path(os.environ["FX_CHART_ARTIFACTS"]);out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
    browser=p.chromium.launch()
    # Compare identical official widget under the actual Next response headers,
    # before testing the embedded app. No interception or market-data extraction.
    def observe(page,label):
        def failed(req):
            u=urlparse(req.url)
            if "tradingview" in (u.hostname or ""):print(label,"NETWORK_FAILURE",u.hostname,u.path,req.failure,flush=True)
        def response(res):
            u=urlparse(res.url)
            if "tradingview" in (u.hostname or "") and (res.request.resource_type=="document" or res.status>=400):
                print(label,"NETWORK_RESPONSE",res.status,u.hostname,u.path,flush=True)
        def message(msg):
            if msg.type=="error":
                # Limit browser diagnostics to error class, CSP or storage/referrer issue.
                text=msg.text
                if any(k in text.lower() for k in ("sandbox","security","storage","blocked","referrer","origin","failed to load","net::","cookie")):
                    print(label,"CONSOLE_ERROR",text[:350].split("?")[0],flush=True)
        page.on("requestfailed",failed);page.on("response",response);page.on("console",message)
        page.on("pageerror",lambda error:print(label,"PAGE_ERROR",str(error)[:250].split("?")[0],flush=True))
    control=browser.new_page(viewport={"width":1440,"height":900})
    observe(control,"NEXT_STANDALONE")
    res=control.goto(BASE+"/widgets/advanced-chart.html")
    print("NEXT_WRAPPER_HEADERS",{k:res.headers.get(k) for k in ("content-security-policy","x-frame-options","referrer-policy","permissions-policy")},flush=True)
    f=control.locator(".tradingview-widget-container iframe")
    try:
        expect(f).to_be_visible(timeout=30000)
        expect(f.content_frame.locator("canvas:visible").first).to_be_visible(timeout=35000)
        print("PASS Next standalone wrapper actual canvas",flush=True)
    except AssertionError:
        print("FAIL Next standalone wrapper actual canvas",flush=True)
    finally:
        control.screenshot(path=str(out/"next-standalone-comparison.png"))
        control.close()
    for width in (1440,390):
        page=browser.new_page(viewport={"width":width,"height":900},is_mobile=width<500,has_touch=width<500)
        observe(page,"NEXT_EMBED")
        def console(msg):
            if msg.type=="error" and ("Content Security Policy" in msg.text or "sandbox" in msg.text.lower()):print("BROWSER_SECURITY",msg.text[:500],flush=True)
        page.on("console",console)
        page.goto(BASE+"/market-quotes")
        consent=page.get_by_role("button",name="Essential only",exact=True)
        if consent.is_visible():consent.click()
        chart=page.get_by_role("region",name="TradingView advanced chart")
        expect(chart.locator("iframe")).to_have_count(0)
        chart.get_by_role("button",name="Load interactive chart").click()
        for symbol,period in (("FX:EURUSD","D"),("OANDA:XAUUSD","60"),("COINBASE:BTCUSD","240"),("TVC:USOIL","D"),("OANDA:SPX500USD","W")):
            chart.get_by_label("Chart instrument").select_option(symbol)
            chart.get_by_label("Chart timeframe").select_option(period)
            provider=chart.locator('iframe[src^="https://www.tradingview-widget.com/embed-widget/advanced-chart/"]')
            expect(provider).to_be_visible(timeout=30000)
            expect(provider).to_have_attribute("sandbox","allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox")
            source=urlparse(provider.get_attribute("src") or "")
            print("PROVIDER_FRAME",source.scheme,source.hostname,source.path,flush=True)
            provider.scroll_into_view_if_needed()
            canvas=provider.content_frame.locator("canvas:visible").first
            try:expect(canvas).to_be_visible(timeout=60000)
            except AssertionError:
                print("FRAME_DIAGNOSTICS",[(urlparse(f.url).hostname,urlparse(f.url).path) for f in page.frames],flush=True)
                print("FRAME_DIMENSIONS",provider.bounding_box(),flush=True)
                chart.screenshot(path=str(out/("failed-"+str(width)+".png")))
                raise
            assert canvas.bounding_box()["width"]>20 and canvas.bounding_box()["height"]>20
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
            expect(chart.get_by_label("Chart instrument")).to_have_value(symbol)
            expect(chart.get_by_label("Chart timeframe")).to_have_value(period)
            expect(chart.get_by_role("link",name="Open chart on TradingView")).to_be_visible()
            from urllib.parse import unquote
            config_text=unquote(provider.get_attribute("src") or "")
            assert symbol in config_text, "Provider configuration lacks selected symbol"
            assert re.search(r'"interval"\s*:\s*"'+re.escape(period)+r'"',config_text), "Provider configuration lacks selected timeframe"
            wait_painted(provider,out/("painted-"+symbol.replace(":","-")+"-"+period+"-"+str(width)+".png"))
            chart.screenshot(path=str(out/("app-"+symbol.replace(":","-")+"-"+period+"-"+str(width)+".png")))
            print("PASS app chart selection, actual external canvas and responsive layout",symbol,period,width,flush=True)
        chart.get_by_role("button",name="Hide interactive chart").click()
        expect(chart.locator("iframe")).to_have_count(0)
        page.close()
    response=browser.new_page().goto(BASE+"/widgets/advanced-chart.html?symbol=INVALID")
    assert "frame-src https://*.tradingview.com" in response.headers["content-security-policy"]
    browser.close()
