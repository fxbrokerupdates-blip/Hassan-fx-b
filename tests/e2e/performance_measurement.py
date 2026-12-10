"""Measured loopback production-build timings; no external resource loading or live load test."""
import os,statistics
from playwright.sync_api import sync_playwright
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
with sync_playwright() as p:
    browser=p.chromium.launch()
    ctx=browser.new_context(viewport={"width":1440,"height":900})
    ctx.route("**/*",lambda route:route.continue_() if route.request.url.startswith(BASE+"/") else route.abort())
    page=ctx.new_page()
    for path in ("/","/brokers","/market-intelligence","/market-quotes","/economic-calendar"):
        measurements=[]
        for i in range(4):
            response=page.goto(BASE+path,wait_until="load")
            assert response and response.status==200,path
            timing=page.evaluate("""()=>{const n=performance.getEntriesByType('navigation')[0];return {ttfb:Math.round(n.responseStart-n.requestStart),dom:Math.round(n.domContentLoadedEventEnd-n.startTime),load:Math.round(n.loadEventEnd-n.startTime),transfer:n.transferSize}}""")
            assert timing["ttfb"]>=0 and timing["dom"]>0 and timing["load"]>=timing["dom"],(path,timing)
            measurements.append(timing)
        print("PERF",path,"first",measurements[0],"repeat median", {k:round(statistics.median([m[k] for m in measurements[1:]])) for k in measurements[0]},flush=True)
    ctx.close();browser.close()
print("PASS measured actual isolated production-build navigation timings; not real-user or internet performance")
