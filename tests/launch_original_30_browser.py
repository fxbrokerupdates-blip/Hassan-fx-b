"""Browser acceptance of the candidate frontend against the current production public read API.
No authentication, no mutation, no fake broker data and no production deployment.
"""
import asyncio, json, os
from pathlib import Path
from playwright.async_api import async_playwright, expect
NAMES={"admirals":"Admirals","avatrade":"AvaTrade","axi":"Axi","blackbull":"BlackBull Markets","cmc-markets":"CMC Markets","eightcap":"Eightcap","etoro":"eToro","exness":"Exness","fbs":"FBS","forex-com":"FOREX.com","fp-markets":"FP Markets","fusion-markets":"Fusion Markets","fxcm":"FXCM","fxpro":"FxPro","fxtm":"FXTM","go-markets":"GO Markets","hfm":"HFM","ic-markets":"IC Markets","ig":"IG","interactive-brokers":"Interactive Brokers","justmarkets":"JustMarkets","oanda":"OANDA","pepperstone":"Pepperstone","plus500":"Plus500","saxo":"Saxo","swissquote":"Swissquote","tickmill":"Tickmill","vantage":"Vantage Markets","xm":"XM","xtb":"XTB"}
HIDDEN_SAMPLE=["octa","d-prime","atfx","liteforex","roboforex","vt-markets","multibank-group"]
BASE=os.environ.get("FX_BROWSER_BASE","http://127.0.0.1:8080/pages/")
async def check(browser,sem,label,fn):
    async with sem:
        context=await browser.new_context(viewport={"width":1440,"height":900},service_workers="block")
        async def readonly(route):
            if route.request.method not in {"GET","HEAD","OPTIONS"}:await route.abort()
            else:await route.continue_()
        await context.route("**/*",readonly)
        page=await context.new_page()
        try:
            await fn(page)
            print("PASS",label,flush=True)
            return {"test":label,"pass":True}
        except Exception as e:
            print("FAIL",label,str(e)[:250],flush=True)
            return {"test":label,"pass":False,"reason":str(e)[:500]}
        finally:await context.close()
async def profile(page,slug,name):
    await page.goto(BASE+"#/brokers/"+slug,wait_until="domcontentloaded",timeout=45000)
    await expect(page.locator("#main h1")).to_have_text(name,timeout=45000)
    tile=page.locator(".bp-hero > .pb-logo")
    await expect(tile).to_have_attribute("data-text-fallback","true")
    await expect(tile.locator("span")).to_have_text(name)
    await expect(tile.locator("img")).to_have_count(0)
    if slug=="justmarkets":
        await expect(page.locator("#main")).to_contain_text("Editorially reviewed — JustMarkets Ltd (Cyprus)")
    for tab in ("accounts","fees","funding","sources","regulation"):
        btn=page.locator('.bp-tabs [data-pp-tab="'+tab+'"]')
        await expect(btn).to_be_visible(timeout=10000)
        await btn.click()
        await expect(btn).to_have_attribute("aria-pressed","true")
    await expect(page.locator("#main h1")).to_have_text(name)
async def hidden(page,slug):
    await page.goto(BASE+"#/brokers/"+slug,wait_until="domcontentloaded",timeout=45000)
    await expect(page.locator("#main")).to_contain_text("Broker not found.",timeout=40000)
    assert await page.locator("#main .bp-hero").count()==0
async def directory(page):
    await page.goto(BASE+"#/brokers",wait_until="domcontentloaded",timeout=45000)
    await expect(page.locator("#pb-results-count")).to_have_text("30 Brokers Found",timeout=45000)
    await page.locator("#bd-size").select_option("50")
    cards=page.locator("[data-broker-card]")
    await expect(cards).to_have_count(30)
    await expect(cards.locator(".pb-logo[data-text-fallback=true]")).to_have_count(30)
    await expect(cards.locator(".pb-logo img")).to_have_count(0)
    assert set(await cards.evaluate_all("els=>els.map(e=>e.dataset.brokerCard)"))==set(NAMES)
    await page.locator("#fx-broker-search").fill("Exness")
    await expect(page.locator("#pb-results-count")).to_have_text("1 Brokers Found")
    assert await cards.first.get_attribute("data-broker-card")=="exness"
    await page.locator("#fx-broker-search").fill("Octa")
    await expect(page.locator("#pb-results-count")).to_have_text("0 Brokers Found")
    await page.locator("#fx-broker-search").fill("")
    await expect(page.locator("#pb-results-count")).to_have_text("30 Brokers Found")
    await page.locator("#pb-sort").select_option("za")
    await expect(cards.first).to_have_attribute("data-broker-card","xtb")
    values=await page.locator("#bd-assets option").evaluate_all("els=>els.map(e=>e.value).filter(Boolean)")
    if values:
        details=page.locator("details").filter(has=page.locator("#bd-assets"))
        if await details.get_attribute("open") is None:
            await details.locator("summary").click()
        await expect(page.locator("#bd-assets")).to_be_visible()
        await page.locator("#bd-assets").select_option(values[0])
        await page.locator("#pb-apply").click()
        assert set(await cards.evaluate_all("els=>els.map(e=>e.dataset.brokerCard)")).issubset(NAMES)
async def comparison(page):
    await page.goto(BASE+"#/brokers/compare?selected=exness%2Cxm%2Cocta",wait_until="domcontentloaded",timeout=45000)
    await expect(page.locator("#bc-count")).to_have_text("2 / 10 selected",timeout=45000)
    await expect(page.locator(".bc-slots")).to_contain_text("Exness")
    await expect(page.locator(".bc-slots")).to_contain_text("XM")
    await expect(page.locator(".bc-slots")).not_to_contain_text("Octa")
    await page.locator("#bc-differences").check()
async def main():
    results=[]
    async with async_playwright() as pw:
        browser=await pw.chromium.launch()
        sem=asyncio.Semaphore(5)
        jobs=[check(browser,sem,"profile:"+slug,lambda p,s=slug,n=name:profile(p,s,n)) for slug,name in NAMES.items()]
        jobs += [check(browser,sem,"hidden:"+s,lambda p,slug=s:hidden(p,slug)) for s in HIDDEN_SAMPLE]
        jobs += [check(browser,sem,"directory-search-sort-filter",directory),check(browser,sem,"comparison-hidden-selection",comparison)]
        results=await asyncio.gather(*jobs)
        await browser.close()
    Path("launch-browser-results.json").write_text(json.dumps(results,indent=2)+"\n")
    print(json.dumps({"passed":sum(r["pass"] for r in results),"total":len(results),"production_deployed":False}))
    if not all(r["pass"] for r in results):raise SystemExit(1)
if __name__=="__main__":asyncio.run(main())
