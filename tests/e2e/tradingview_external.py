"""Real provider acceptance. No mocked vendor requests or extracted quote values."""
import os,time
from pathlib import Path
from chart_visual import wait_painted
from playwright.sync_api import sync_playwright,expect
base=os.environ.get("FX_CHART_TEST_URL","http://localhost:3100")
assert base.startswith("http://localhost:")
out=Path(os.environ["FX_CHART_ARTIFACTS"]);out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
    browser=p.chromium.launch()
    for width,symbol,interval in [(1440,"FX:EURUSD","D"),(390,"OANDA:XAUUSD","60"),(1440,"COINBASE:BTCUSD","240"),(390,"TVC:USOIL","D"),(1440,"OANDA:SPX500USD","W")]:
        page=browser.new_page(viewport={"width":width,"height":850})
        try:
            page.goto(base+"/widgets/advanced-chart.html?symbol="+symbol+"&interval="+interval)
            frame_element=page.locator(".tradingview-widget-container iframe")
            expect(frame_element).to_be_visible(timeout=30000)
            frame=frame_element.content_frame
            # A real painted chart canvas, not just a wrapper frame, is required.
            canvas=frame.locator("canvas:visible").first
            expect(canvas).to_be_visible(timeout=60000)
            assert canvas.bounding_box()["width"]>20
            assert canvas.bounding_box()["height"]>20
            expect(page.locator(".tradingview-widget-copyright")).to_contain_text("TradingView")
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
            wait_painted(frame_element,out/("painted-"+symbol.replace(":","-")+"-"+interval+"-"+str(width)+".png"))
            page.screenshot(path=str(out/(symbol.replace(":","-")+"-"+interval+"-"+str(width)+".png")))
            print("PASS external chart canvas, attribution and width",symbol,interval,width,flush=True)
        finally:page.close()
    page=browser.new_page()
    page.goto(base+"/widgets/advanced-chart.html?symbol=UNSUPPORTED")
    expect(page.get_by_role("status")).to_contain_text("Unsupported chart selection")
    expect(page.locator("iframe")).to_have_count(0)
    browser.close()
