"""Loopback fixture tests only. No production writes or live data acceptance."""
import json, os, pathlib, sys
from urllib.parse import urlsplit, parse_qs
from playwright.sync_api import sync_playwright
BASE=os.environ.get("QA_BASE","http://127.0.0.1:8765")
assert urlsplit(BASE).hostname in ("127.0.0.1","localhost")
OUT=pathlib.Path(os.environ.get("QA_OUTPUT","ui-evidence/after")); OUT.mkdir(parents=True,exist_ok=True)
WIDTHS=[320,390,768,1024,1366,1440,1920,2560]
BROKERS=[dict(id="qa-"+str(i),slug="qa-broker-"+str(i).zfill(2),name="QA Broker "+str(i).zfill(2),website_url="https://example.com",short_description="Isolated browser fixture, not a real broker.",headquarters="QA Region",is_sponsored=False,affiliate_disclosure="",last_verified_at="2026-12-01",founded_year=2005,platforms=["MT4","MT5","WebTrader"],account_types=["Standard"],min_deposit="USD 100",instruments=["Forex"],payment_methods=["Bank transfer"],editorial_review="",countries_served=["QA Region"]) for i in range(1,13)]
REGS=[dict(broker_id=b["id"],regulator="FCA — QA fixture",jurisdiction="UK",status="recorded",license_number="QA-ONLY",verification_url="https://example.com",verified_at="2026-12-01") for b in BROKERS]
RATES=[dict(currency=c,period=d,units_per_eur=v+o) for c,v in [("USD",1.1),("GBP",.85),("JPY",160),("AUD",1.65),("NZD",1.8),("CAD",1.45),("CHF",.95)] for d,o in [("2026-12-01",0),("2026-12-02",.001)]]
def intercept(route):
    u=urlsplit(route.request.url)
    if u.netloc==urlsplit(BASE).netloc: route.continue_(); return
    if route.request.method=="OPTIONS":
        route.fulfill(status=204,headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"*","Access-Control-Allow-Methods":"GET,OPTIONS"}); return
    if "/rest/v1/" in u.path and route.request.method=="GET":
        table=u.path.rsplit("/",1)[-1]; q=parse_qs(u.query)
        data={"brokers":BROKERS,"broker_regulations":REGS,"fx_reference_rates":RATES}.get(table,[])
        for k in ("slug","broker_id","currency"):
            v=q.get(k,[""])[0]
            if v.startswith("eq."): data=[r for r in data if str(r.get(k))==v[3:]]
        if "limit" in q: data=data[:int(q["limit"][0])]
        route.fulfill(status=200,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(data)); return
    route.abort()
results=[]
def check(label,ok,detail=""): results.append(dict(name=label,passed=bool(ok),detail=str(detail)))
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    for w in WIDTHS:
        ctx=browser.new_context(viewport={"width":w,"height":900},reduced_motion="reduce")
        ctx.route("**/*",intercept)
        page=ctx.new_page(); errors=[]
        page.on("pageerror",lambda e:errors.append(str(e)))
        for name,path,selector in [("home","/","#v2-home-brokers .hp-broker-line"),("directory","/brokers",".bd-table tbody tr"),("profile","/brokers/qa-broker-01",".bp-reference .bp-hero"),("comparison","/brokers/compare?selected=qa-broker-01,qa-broker-02",".bc-table tbody tr.bc-data-row")]:
            try:
                page.goto(BASE+"/pages/#"+path,wait_until="domcontentloaded")
                page.locator(selector).first.wait_for(state="visible",timeout=25000)
                page.screenshot(path=str(OUT/f"{w}-{name}.png"),full_page=True,animations="disabled")
                dims=page.evaluate("({scroll:document.documentElement.scrollWidth,viewport:document.documentElement.clientWidth,overflow:[...document.querySelectorAll(\'body *\')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.right>innerWidth+1&&!e.closest(\'.bd-table-scroll,.bp-table-scroll,.bp-tabs,#nav,.fx-master-ticker\')}).slice(0,12).map(e=>({tag:e.tagName,cls:String(e.className).slice(0,90),right:Math.round(e.getBoundingClientRect().right)}))})")
                check(f"{w} {name} containment",dims["scroll"]<=dims["viewport"]+1,dims)
                check(f"{w} {name} route",page.locator("text=Unable to open page").count()==0)
                if name=="home":
                    check(f"{w} brand yellow token",page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--fx-brand-gold').trim()")=="#f6c20c")
                    check(f"{w} brand signup background",page.locator("#member-signup-link").evaluate("(e)=>getComputedStyle(e).backgroundColor")=="rgb(246, 194, 12)")
                    if page.locator(".hp-calendar-empty").count():
                        check(f"{w} honest calendar empty state",page.locator(".hp-calendar-empty strong").inner_text()=="Upcoming events unavailable")
                        check(f"{w} calendar destination",page.locator(".hp-calendar .hp-panel-action").get_attribute("href")=="#/economic-calendar")
                    check(f"{w} decorative financial artwork",page.locator('.hp-financial-art[aria-hidden="true"] svg').count()==1)
                    check(f"{w} program artwork",page.locator('.hp-program-art[aria-hidden="true"] svg').count()==2)
                    check(f"{w} actual FX sparklines",page.locator('.hp-real-spark polyline').count()==5)
                    if page.locator("#v2-dott").count():
                        check(f"{w} crown artwork",page.locator('.hp-crown-art[aria-hidden="true"] svg').count()==1)
                    check(f"{w} reduced motion",page.locator(".hp-financial-art").evaluate("(e)=>getComputedStyle(e).animationName")=="none")
                    page.locator('[data-hp-strength="7"]').click()
                    check(f"{w} strength period selected",page.locator('[data-hp-strength="7"]').get_attribute("aria-pressed")=="true")
                    page.locator('[data-hp-strength="1"]').click()
                    check(f"{w} daily strength restored",page.locator("#hp-strength-values .v2-strength").count()==8)
                    page.locator(".hp-search-scope").select_option("markets")
                    check(f"{w} scoped search label",page.locator("#header-search input").get_attribute("placeholder")=="Search markets…")
                    page.locator(".hp-nav-toggle").first.click()
                    check(f"{w} navigation popup",page.locator(".hp-nav-popup:popover-open").count()==1)
                    page.keyboard.press("Escape")
                    check(f"{w} navigation escape",page.locator(".hp-nav-popup:popover-open").count()==0)
                    page.locator('[data-hp-market="metals"]').click()
                    check(f"{w} commodities provider host",page.locator("#hp-provider-quotes").count()==1)
                    page.locator('[data-hp-market="fx"]').click()
                    check(f"{w} FX snapshot restored",page.locator(".hp-market-mini").count()==5)
                if name=="directory":
                    check(f"{w} table rows",page.locator(".bd-table tbody tr").count()==12)
                    check(f"{w} directory art",page.locator(".bd-hero-emblem svg").count()==1)
                    check(f"{w} directory shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} comparison slots",page.locator("#bd-selected .bd-slot").count()==4)
                    check(f"{w} inventory statistics",page.locator(".bd-stat").count()==3)
                    check(f"{w} no nested vertical scrollbar",page.locator(".bd-table-scroll").evaluate("(e)=>e.scrollHeight<=e.clientHeight+1"))
                    check(f"{w} extra columns initially hidden",not page.locator(".bd-table th.bd-extra-col").first.is_visible())
                    page.locator("#bd-extra-columns").click()
                    check(f"{w} extra columns accessible",page.locator(".bd-table th.bd-extra-col").first.is_visible())
                    page.locator("#bd-extra-columns").click()
                    check(f"{w} search text contrast",page.locator("#header-search input").evaluate("(e)=>getComputedStyle(e,'::placeholder').color")=="rgb(82, 97, 117)")
                    if w<768: page.locator("#bd-mobile-filter").click()
                    check(f"{w} premium filter groups",page.locator(".bd-filter-summary").count()==8)
                    check(f"{w} smart filters",page.locator(".bd-smart-filters").count()==1)
                    check(f"{w} optional groups collapsed",page.locator(".bd-smart-filters > details").nth(3).get_attribute("open") is None)
                    check(f"{w} native platform tiles",page.locator(".bd-platform-tile input").count()==2)
                    check(f"{w} vector regulation flag",page.locator('#bd-regulators .bd-reg-flag svg').count()>=1)
                    check(f"{w} platform checkbox and icon separate",page.locator(".bd-platform-tile").first.evaluate("(e)=>{const a=e.querySelector('input').getBoundingClientRect(),b=e.querySelector('.bd-platform-art').getBoundingClientRect();return a.bottom<=b.top+1}"))
                    tile=page.locator(".bd-platform-tile").first
                    tile.locator("input").check()
                    check(f"{w} native tile selection",tile.locator("input").is_checked())
                    tile.locator("input").uncheck()

                    page.locator('[data-bd-deposit-preset="100"]').click()
                    check(f"{w} deposit preset amount",page.locator("#bd-max-deposit").input_value()=="100")
                    check(f"{w} deposit preset selected",page.locator('[data-bd-deposit-preset="100"]').get_attribute("aria-pressed")=="true")
                    check(f"{w} deposit preset applies real filter",page.locator("#bd-deposit-enabled").is_checked())
                    page.locator(".bd-filter-head [data-bd-reset]").click()
                    check(f"{w} reset clears preset",page.locator('[data-bd-deposit-preset="100"]').get_attribute("aria-pressed")=="false")

                    reg=page.locator('input[name="bd-reg"][value="FCA"]')
                    check(f"{w} custom checkbox",reg.evaluate("(e)=>getComputedStyle(e).appearance")=="none")
                    reg.check()
                    check(f"{w} regulator selected",page.locator("#bd-filter-count").inner_text()=="1 active")
                    check(f"{w} regulator badge",page.locator("#bd-regulators .bd-count-badge").first.inner_text()=="12")
                    page.locator('[data-bd-chip="bd-reg:FCA"]').click()
                    check(f"{w} remove regulator chip",not reg.is_checked())
                    page.locator("#bd-max-deposit").fill("75")
                    check(f"{w} deposit readout",page.locator("#bd-deposit-value").inner_text()=="$75")
                    check(f"{w} deposit active",page.locator("#bd-deposit-enabled").is_checked())
                    page.locator('[data-bd-chip="deposit"]').click()
                    check(f"{w} deposit chip removed",not page.locator("#bd-deposit-enabled").is_checked())
                    summary=page.locator(".bd-filter-summary").first
                    summary.click()
                    check(f"{w} accordion collapse",not reg.is_visible())
                    summary.click()
                    check(f"{w} accordion expand",reg.is_visible())
                    page.locator(".bd-filter-head [data-bd-reset]").click()
                    check(f"{w} filter reset",page.locator("#bd-filter-count").inner_text()=="0 active")
                    page.locator("#fx-broker-search").fill("QA Broker 01")
                    check(f"{w} search",page.locator(".bd-table tbody tr").count()==1)
                    check(f"{w} search chip",page.locator('[data-bd-chip="search"]').count()==1)
                    page.locator('[data-bd-chip="search"]').click()
                    check(f"{w} clear chip restores results",page.locator(".bd-table tbody tr").count()==12)
                    page.locator("#fx-broker-search").fill("")
                    page.locator("[data-select-broker]").nth(0).check()
                    page.locator("[data-select-broker]").nth(1).check()
                    check(f"{w} comparison",page.locator("#pb-compare").is_enabled())
                    check(f"{w} selected slots",page.locator(".bd-slot-filled").count()==2)
                    for i in range(2,10): page.locator("[data-select-broker]").nth(i).check()
                    check(f"{w} directory ten selections",page.locator(".bd-slot-filled").count()==10)
                    check(f"{w} directory limit",page.locator("[data-select-broker]").nth(10).is_disabled())
                    page.locator("[data-select-broker]").nth(9).uncheck()
                    check(f"{w} directory limit released",page.locator("[data-select-broker]").nth(10).is_enabled())
                    for i in range(2,9): page.locator("[data-select-broker]").nth(i).uncheck()

                    page.locator("#pb-grid-view").click()
                    check(f"{w} card view",page.locator(".bd-card").count()==12)
                    page.locator("#pb-list-view").click()
                    page.locator("#fx-broker-search").focus()
                    page.keyboard.press("Tab")
                    focus=page.evaluate("(()=>{const s=getComputedStyle(document.activeElement);return {width:parseFloat(s.outlineWidth),style:s.outlineStyle}})()")
                    check(f"{w} keyboard focus",focus["width"]>=2 and focus["style"]!="none",focus)
                if name=="comparison":
                    check(f"{w} comparison navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} preselected brokers",page.locator(".bc-slot-selected").count()==2)
                    check(f"{w} collapsed picker controls",page.locator(".bc-picker[open]").count()==0 and not page.locator("[data-bc-search]").first.is_visible())
                    check(f"{w} differences switch",page.locator("#bc-differences").get_attribute("role")=="switch")
                    if w>=1366:
                        check(f"{w} compact selection",page.locator(".bc-slots").bounding_box()["height"]<=135)
                        check(f"{w} compact feature width",page.locator(".bc-table thead th").first.bounding_box()["width"]/page.locator(".bc-table").bounding_box()["width"]<=0.23)

                    check(f"{w} unique selection",page.locator('[data-compare]').nth(1).locator('option[value="qa-broker-01"]').count()==0)
                    check(f"{w} regulatory records",page.locator(".bc-table").get_by_text("FCA",exact=True).count()==2)
                    check(f"{w} missing fee data",page.locator(".bc-unavailable").count()>=4)
                    page.locator("#bc-differences").check()
                    check(f"{w} difference filter",page.locator(".bc-no-differences").count()==1)
                    page.locator("#bc-differences").uncheck()
                    check(f"{w} no empty selection slots",page.locator(".bc-slot:visible").count()==2)
                    page.locator("#bc-add").click()
                    page.locator("#bc-add-search").fill("QA Broker 03")
                    check(f"{w} searchable selection",page.locator("#bc-add-choice option").count()==2)
                    page.locator("#bc-add-choice").select_option("qa-broker-03")
                    check(f"{w} add picker closes",not page.locator("#bc-add-picker").is_visible())
                    check(f"{w} add broker",page.locator(".bc-slot-selected").count()==3)
                    check(f"{w} picker closes on selection",page.locator(".bc-picker[open]").count()==0)
                    page.locator('[data-bc-remove="2"]').click()
                    check(f"{w} remove broker",page.locator(".bc-slot-selected").count()==2)
                    for i in range(2,10):
                        page.locator("#bc-add").click()
                        page.locator("#bc-add-choice").select_option(f"qa-broker-{i+1:02d}")
                    check(f"{w} ten selected",page.locator(".bc-slot-selected").count()==10)
                    check(f"{w} ten broker columns",page.locator(".bc-table thead th").count()==11)
                    check(f"{w} ten broker cap",page.locator("[data-compare]").count()==10 and page.locator("#bc-add").is_disabled())
                    check(f"{w} no extra blank cards",page.locator(".bc-slot:visible").count()==10)
                    if w<1920:
                        check(f"{w} wide table contained",page.locator(".bc-wide-table").evaluate("(e)=>e.scrollWidth>e.clientWidth"))
                    check(f"{w} feature frozen",page.locator(".bc-table tbody th[scope=row]").first.evaluate("(e)=>getComputedStyle(e).position")=="sticky")
                    check(f"{w} broker headings frozen",page.locator(".bc-table thead th").nth(1).evaluate("(e)=>getComputedStyle(e).position")=="sticky")
                    page.locator("#bc-differences").check()
                    check(f"{w} difference filter ten brokers",page.locator(".bc-table thead th").count()==11)
                    page.locator("#bc-differences").uncheck()
                    page.locator('[data-bc-remove="9"]').click()
                    check(f"{w} remove tenth broker",page.locator(".bc-slot-selected").count()==9 and page.locator("#bc-add").is_enabled())

                    page.locator("#bc-clear").click()
                    check(f"{w} clear comparison",page.locator(".bc-empty").count()==1)
                    check(f"{w} empty difference disabled",page.locator("#bc-differences").is_disabled())
                if name=="profile":
                    page.locator(".bp-tabs [data-pp-tab=accounts]").click()
                    check(f"{w} account tab",page.locator("#pp-content h2").first.inner_text()=="Account Types")
                    page.locator(".bp-tabs [data-pp-tab=overview]").click()
                    check(f"{w} overview",page.locator(".bp-overview-top").count()==1)
                    page.locator("#pp-save").click()
                    check(f"{w} save",page.locator("#pp-save").get_attribute("aria-pressed")=="true")
            except Exception as e:
                check(f"{w} {name} render",False,str(e))
                try: page.screenshot(path=str(OUT/f"{w}-{name}-failure.png"),full_page=True)
                except Exception: pass
        check(f"{w} no page exceptions",not errors,errors)
        ctx.close()
    browser.close()
report={"fixture_only":True,"widths":WIDTHS,"captures":len(list(OUT.glob("*.png"))),"checks":results,"failures":[r for r in results if not r["passed"]]}
(OUT/"report.json").write_text(json.dumps(report,indent=2))
print(json.dumps({"captures":report["captures"],"checks":len(results),"failures":report["failures"]}))
if report["failures"] or report["captures"]!=32: sys.exit(1)
