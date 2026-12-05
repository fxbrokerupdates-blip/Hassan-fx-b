"""Retrieve public brand artwork from the actual official home page, never approve automatically."""
import base64, hashlib, json
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright

targets=[("fxglobe","https://www.fxglobe.eu/"),("mitrade","https://www.mitrade.eu/en"),("iforex","https://www.iforex.eu/")]
with sync_playwright() as p:
 browser=p.chromium.launch()
 for slug,url in targets:
  context=browser.new_context(viewport={"width":1440,"height":900},device_scale_factor=1)
  try:
   page=context.new_page()
   response=page.goto(url,wait_until="domcontentloaded",timeout=20000)
   if not response or response.status>=400 or urlparse(page.url).hostname not in (urlparse(url).hostname,urlparse(url).hostname.removeprefix("www."),"www."+urlparse(url).hostname.removeprefix("www.")):
    print("UNAVAILABLE",slug,response.status if response else None);continue
   page.wait_for_timeout(1000)
   # Only visible, explicitly logo-labelled elements in the site's navigation/home link.
   candidates=page.locator('header img, header svg, nav img, nav svg, a[href="/"] img, a[href="/"] svg, a[href="/en"] img, a[href="/en"] svg, [class*="logo"] img, [class*="logo"] svg, img[alt*="logo" i], img[src*="logo" i]')
   for i in range(min(candidates.count(),80)):
    node=candidates.nth(i)
    if not node.is_visible():continue
    meta=node.evaluate("""el=>({tag:el.tagName,src:el.currentSrc||el.getAttribute('src'),alt:el.getAttribute('alt'),cls:el.getAttribute('class'),label:el.getAttribute('aria-label'),outer:el.outerHTML.slice(0,350),parent:el.parentElement.outerHTML.slice(0,300),rect:{w:el.getBoundingClientRect().width,h:el.getBoundingClientRect().height}})""")
    w,h=meta["rect"]["w"],meta["rect"]["h"]
    if w<45 or h<12 or w>450 or h>180:continue
    if not ("logo" in json.dumps(meta).lower() or slug in json.dumps(meta).lower()):continue
    data=node.screenshot(timeout=4000,animations="disabled")
    if len(data)>40000:continue
    print("LOGO_EVIDENCE",json.dumps({"slug":slug,"page":page.url,"element":meta,"bytes":len(data),"sha256":hashlib.sha256(data).hexdigest(),"png":base64.b64encode(data).decode()}),flush=True)
    break
   else: print("NO_EXACT_LOGO",slug)
  except Exception as e: print("UNAVAILABLE",slug,type(e).__name__,str(e)[:200])
  finally:context.close()
 # Read current public disclosure pages independently; no login or external messages.
 pages=[
 ("fxglobe","https://www.fxglobe.eu/trading/account-types/"),
 ("fxglobe","https://www.fxglobe.eu/trading/conditions/"),
 ("fxglobe","https://www.fxglobe.eu/stocks/"),
 ("fxglobe","https://www.fxglobe.eu/trading/deposits/"),
 ("fxglobe","https://www.fxglobe.eu/trading/withdrawals/"),
 ("mitrade","https://www.mitrade.eu/en/support/help-centre/open-account/rading-account-types"),
 ("mitrade","https://www.mitrade.eu/en/support/help-centre/platform/mitrade-trading-leverage"),
 ("mitrade","https://www.mitrade.eu/en/about-us/charges"),
 ("iforex","https://www.iforex.eu/trading/pricing/"),
 ("iforex","https://www.iforex.eu/trading/withdrawal-deposit-methods/"),
 ("mfsa","https://www.mfsa.mt/publication/regulatory-action-against-trive-financial-services-europe-limited-the-company/"),
 ]
 for slug,url in pages:
  ctx=browser.new_context()
  try:
   page=ctx.new_page();resp=page.goto(url,wait_until="domcontentloaded",timeout=12000)
   if not resp or resp.status>=400:print("DISCLOSURE_UNAVAILABLE",slug,url,resp.status if resp else None,flush=True);continue
   if urlparse(page.url).hostname!=urlparse(url).hostname:print("DISCLOSURE_REDIRECT",slug,url,page.url,flush=True);continue
   page.wait_for_timeout(500)
   body=page.locator("main").first if page.locator("main").count() else page.locator("body")
   excerpt=body.inner_text(timeout=5000)
   # Bounded public text; no credentials, cookies, headers or account data.
   print("DISCLOSURE",json.dumps({"slug":slug,"url":page.url,"status":resp.status,"text":excerpt[:18000]}),flush=True)
  except Exception as e:print("DISCLOSURE_UNAVAILABLE",slug,url,type(e).__name__,str(e)[:150],flush=True)
  finally:ctx.close()
 browser.close()
