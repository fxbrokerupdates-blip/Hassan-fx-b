"""Loopback fixture tests only. No production writes or live data acceptance."""
import json, os, pathlib, sys
from datetime import datetime,timezone
from urllib.parse import urlsplit, parse_qs
from playwright.sync_api import sync_playwright
BASE=os.environ.get("QA_BASE","http://127.0.0.1:8765")
assert urlsplit(BASE).hostname in ("127.0.0.1","localhost")
OUT=pathlib.Path(os.environ.get("QA_OUTPUT","ui-evidence/after")); OUT.mkdir(parents=True,exist_ok=True)
WIDTHS=[320,390,768,1024,1366,1440,1920,2560]
BROKERS=[dict(id="qa-"+str(i),slug="qa-broker-"+str(i).zfill(2),name="QA Broker "+str(i).zfill(2),website_url="https://example.com",short_description="Isolated browser fixture, not a real broker.",headquarters="QA Region",is_sponsored=False,affiliate_disclosure="",last_verified_at="2026-12-01",founded_year=2005,platforms=["MT4","MT5","WebTrader"],account_types=["Standard"],min_deposit="USD 100",instruments=["Forex"],payment_methods=["Bank transfer"],editorial_review="",countries_served=["QA Region"]) for i in range(1,13)]
REGS=[dict(broker_id=b["id"],regulator="FCA — QA fixture",jurisdiction="UK",status="recorded",license_number="QA-ONLY",verification_url="https://example.com",verified_at="2026-12-01") for b in BROKERS]
RATES=[dict(currency=c,period=d,units_per_eur=v+o) for c,v in [("USD",1.1),("GBP",.85),("JPY",160),("AUD",1.65),("NZD",1.8),("CAD",1.45),("CHF",.95)] for d,o in [("2026-12-01",0),("2026-12-02",.001)]]
# Synthetic test data only; entity separation, conflict and stale-value protection.
def qa_fact(field,value,entity="QA Entity A",jurisdiction="QA Region A",account="Standard",status="source_disclosure",category="account",checked=None):
    return dict(category=category,field=field,value=value,entity=entity,jurisdiction=jurisdiction,account=account,status=status,source="https://example.org/qa-fixture",checkedOn=checked or datetime.now(timezone.utc).date().isoformat(),restrictions="Synthetic fixture only; not a real broker.")
PROFILE_FACTS=[qa_fact("Minimum deposit","USD 123"),qa_fact("Spread","0.7 pips"),qa_fact("Commission","USD 4 per lot"),qa_fact("Maximum leverage","1:30"),qa_fact("Margin call","80%"),qa_fact("Minimum lot size","0.01 lot"),qa_fact("Withdrawal fees","USD 12",category="payment"),qa_fact("Withdrawal processing time","Two working days",category="payment"),qa_fact("Minimum deposit","USD 456",entity="QA Entity B",jurisdiction="QA Region B",account="Pro"),qa_fact("Spread","0.2 pips",entity="QA Entity B",jurisdiction="QA Region B",account="Pro"),qa_fact("Spread","0.9 pips",entity="QA Entity B",jurisdiction="QA Region B",account="Pro",status="conflicting"),qa_fact("Commission","USD 999",entity="QA Entity B",jurisdiction="QA Region B",account="Pro",status="historical",checked="2020-01-01")]
def intercept(route):
    u=urlsplit(route.request.url)
    if u.netloc==urlsplit(BASE).netloc: route.continue_(); return
    if route.request.method=="OPTIONS":
        route.fulfill(status=204,headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"*","Access-Control-Allow-Methods":"GET,OPTIONS"}); return
    if u.hostname=="showmytrades.com" and u.path=="/api/public/calendar/v1":
        fixture_now=datetime.now(timezone.utc)
        ts=int(fixture_now.timestamp())+3600
        rows=[dict(id="qa-forecast-only",title="QA forecast release",currency="GBP",impact="high",ts=ts,time=datetime.fromtimestamp(ts,timezone.utc).isoformat(),status="scheduled",confidence="official",forecast="1.2%",previous="1.1%",actual="9.9%")]
        route.fulfill(status=200,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(dict(events=rows,generated_at=fixture_now.isoformat(),server_time=int(fixture_now.timestamp()))));return
    if u.hostname=="fx-broker-calendar-api.vercel.app" and u.path=="/api/calendar/public" and route.request.method=="GET":
        now=datetime.now(timezone.utc)
        today=now.date().isoformat()
        rows=[dict(date=today,utc=None,currency=cc,name=name,provider="Fixture only",url="https://example.com",impact=impact) for cc,name,impact in [("USD","QA high release","High"),("USD","QA medium release","Medium"),("EUR","QA euro release","High")]]
        route.fulfill(status=200,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(dict(schema=1,generatedAt=now.isoformat(),scheduleChecked=today,mode="curated-only",events=rows)));return
    if "/rest/v1/" in u.path and route.request.method=="GET":
        table=u.path.rsplit("/",1)[-1]; q=parse_qs(u.query)
        if table=="brokers" and q.get("select")==["profile_facts"]:
            # qa-02 simulates the old production schema without the optional column.
            if q.get("id")==["eq.qa-2"]:
                route.fulfill(status=400,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(dict(code="42703",message="column profile_facts does not exist")));return
            data=[dict(profile_facts=PROFILE_FACTS)] if q.get("id")==["eq.qa-1"] else [dict(profile_facts=[])]
            route.fulfill(status=200,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(data));return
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
        for name,path,selector in [("home","/","#v2-home-brokers .hp-broker-line"),("directory","/brokers",".bd-table tbody tr"),("profile","/brokers/qa-broker-01",".bp-reference .bp-hero"),("comparison","/brokers/compare?selected=qa-broker-01,qa-broker-02",".bc-table tbody tr.bc-data-row"),("regulation","/broker-safety",".rs-regulator"),("promotions","/category/promotions-bonuses",".pm-empty"),("news","/news",".nd-enterprise .nd-empty"),("markets","/markets",".mv-enterprise #mv-chart"),("calendar","/economic-calendar",".ec-enterprise #fx-calendar")]:
            try:
                page.goto(BASE+"/pages/#"+path,wait_until="domcontentloaded")
                page.locator(selector).first.wait_for(state="visible",timeout=25000)
                page.screenshot(path=str(OUT/f"{w}-{name}.png"),full_page=True,animations="disabled")
                dims=page.evaluate("({scroll:document.documentElement.scrollWidth,viewport:document.documentElement.clientWidth,overflow:[...document.querySelectorAll(\'body *\')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.right>innerWidth+1&&!e.closest(\'.bd-table-scroll,.bp-table-scroll,.bp-tabs,#nav,.fx-master-ticker\')}).slice(0,12).map(e=>({tag:e.tagName,cls:String(e.className).slice(0,90),right:Math.round(e.getBoundingClientRect().right)}))})")
                if dims["scroll"]>dims["viewport"]+1:
                    dims["layoutDiagnostics"]=page.evaluate("""() => {
                      const viewport=document.documentElement.clientWidth;
                      const describe=e=>{const r=e.getBoundingClientRect(),s=getComputedStyle(e);return {tag:e.tagName,cls:String(e.className).slice(0,120),id:e.id,left:Math.round(r.left),right:Math.round(r.right),width:Math.round(r.width),client:e.clientWidth,scroll:e.scrollWidth,overflowX:s.overflowX,position:s.position,marginRight:s.marginRight,paddingRight:s.paddingRight,boxSizing:s.boxSizing}};
                      const containers=[...document.querySelectorAll('html,body,header,main,footer,.header,#nav,#fx-master-ticker,.bd-directory,.bd-layout,.bd-filters,.bd-center,.bd-rail,.bd-table-scroll')].map(describe);
                      const spills=[...document.querySelectorAll('body *')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&e.scrollWidth>e.clientWidth+1&&getComputedStyle(e).overflowX==='visible'&&!e.closest('.bd-table-scroll,.bp-table-scroll,#nav,#fx-master-ticker')}).map(describe).slice(0,25);
                      const probe=document.createElement('style');probe.textContent='*::before,*::after{content:none!important}';document.head.append(probe);const withoutPseudo=document.documentElement.scrollWidth;probe.remove();
                      return {viewport,containers,spills,withoutPseudo};
                    }""")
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
                    page.wait_for_function("() => document.querySelector('#fx-broker-search')?.value === '' && document.querySelectorAll('.bd-table tbody tr').length === 12",timeout=5000)
                    check(f"{w} clear chip restores results",page.locator(".bd-table tbody tr").count()==12 and page.locator("#fx-broker-search").input_value()=="")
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
                if name=="calendar":
                    check(f"{w} calendar shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} calendar shared shell",page.locator(".ec-enterprise.bd-enterprise").count()==1)
                    check(f"{w} calendar default importance",page.locator('[data-ec-impact="medium-high"]').get_attribute("aria-pressed")=="true")
                    page.locator('[data-ec-impact="high"]').click()
                    page.locator("#ec-country").select_option("us")
                    page.locator("#fx-calendar .fx-ec-more summary").click()
                    page.locator('#fx-calendar select[aria-label="Calendar date range"]').select_option("all")
                    page.locator("#fx-calendar .fx-ec-more summary").click()
                    page.locator("#fx-calendar tbody tr.fx-ec-release").first.wait_for(state="visible",timeout=10000)
                    check(f"{w} native calendar filter",page.locator("#fx-calendar tbody tr.fx-ec-release").count()==1 and "QA high release" in page.locator("#fx-calendar tbody").inner_text())
                    check(f"{w} calendar no TradingView widget",page.locator("#fx-calendar iframe,#fx-calendar script[src*='tradingview']").count()==0)
                    check(f"{w} calendar values columns",page.locator("#fx-calendar thead th").count()==7)
                    check(f"{w} single calendar toolbar",page.locator(".ec-enterprise .ec-toolbar").count()==1)
                    check(f"{w} calendar date grouping",page.locator("#fx-calendar .fx-ec-day").count()==1)
                    page.locator("#fx-calendar .fx-ec-event-button").first.click()
                    check(f"{w} calendar detail dialog",page.locator(".fx-ec-detail[open]").count()==1)
                    page.locator(".fx-ec-detail button").click()
                    geometry=page.locator("#fx-calendar table").evaluate("""t=>{const cells=[...t.tHead.rows[0].cells].map(c=>c.getBoundingClientRect());return {ordered:cells.every((c,i)=>c.width>=55&&(!i||c.left>=cells[i-1].right-1)),eventWidth:cells[3].width,rowHeight:t.querySelector('tr.fx-ec-release').getBoundingClientRect().height,legacy:t.closest('.nd-calendar-table')!==null}}""")
                    check(f"{w} calendar seven non-overlapping columns",geometry["ordered"] and geometry["eventWidth"]>=240 and not geometry["legacy"],geometry)
                    check(f"{w} compact calendar row",geometry["rowHeight"]<=76,geometry)
                    page.locator("#ec-country").select_option("gb")
                    page.locator("#fx-calendar .fx-ec-release").first.wait_for(state="visible",timeout=10000)
                    check(f"{w} forecast data displayed", "1.2%" in page.locator("#fx-calendar tbody").inner_text() and "9.9%" not in page.locator("#fx-calendar tbody").inner_text())
                    page.locator("#ec-reset").click()
                    check(f"{w} calendar reset",page.locator("#ec-country").input_value()=="all" and page.locator('[data-ec-impact="medium-high"]').get_attribute("aria-pressed")=="true")
                    check(f"{w} calendar full width",page.locator("#fx-calendar").evaluate("(e)=>e.getBoundingClientRect().right<=innerWidth+1"))
                    check(f"{w} calendar source fallback",page.locator(".ec-official summary").count()==1)
                if name=="markets":
                    check(f"{w} markets shared shell",page.locator(".mv-enterprise.bd-enterprise").count()==1)
                    check(f"{w} markets shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} markets native chart toolbar only",page.locator(".mv-timeframes").count()==0)
                    check(f"{w} single shared reference ticker",page.locator("#fx-master-ticker").count()==1 and page.locator("#mv-ticker").count()==0)
                    check(f"{w} chart controls visible",page.locator("#mv-fullscreen").is_visible() and page.locator("#mv-favourite").is_visible())
                    check(f"{w} chart height",page.locator("#mv-chart").evaluate("(e)=>e.getBoundingClientRect().height")>=390)
                    check(f"{w} full width market research groups",page.locator(".mv-core > .mv-lower").count()==1)
                    page.locator(".mv-instrument-picker summary").click()
                    page.locator("#mv-symbol-search").fill("bitcoin")
                    check(f"{w} instrument search",page.locator("#mv-symbol-options button").count()==1)
                    page.locator('[data-mv-option="btcusd"]').click()
                    check(f"{w} picker closes",not page.locator(".mv-instrument-picker").get_attribute("open"))
                    check(f"{w} footer links separate",page.locator(".hp-foot-links a").first.evaluate("(e)=>getComputedStyle(e).display")=="block")
                    check(f"{w} market quotes compact widget config",page.locator("#mv-indices script[src*='market-overview'],#mv-commodities script[src*='market-overview'],#mv-crypto script[src*='market-overview']").count()==3)
                    check(f"{w} instrument selection",page.locator("#mv-symbol-name").inner_text()=="BTCUSD")
                    page.locator("#mv-favourite").click()
                    check(f"{w} instrument favourite",page.locator("#mv-favourite").get_attribute("aria-pressed")=="true")
                    check(f"{w} selected market shortcut",page.locator('[data-mv-pick="btcusd"]').get_attribute("aria-pressed")=="true")
                    page.locator('[data-mv-tab="forex"]').click()
                    check(f"{w} market category chart",page.locator("#mv-symbol-name").inner_text()=="EURUSD")
                    check(f"{w} market watch category",page.locator("#mv-watch-filter").input_value()=="forex")
                if name=="news":
                    check(f"{w} news shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} news shared shell",page.locator(".nd-enterprise.bd-enterprise").count()==1)
                    check(f"{w} news light theme",page.locator(".nd-enterprise .nd-latest").evaluate("(e)=>getComputedStyle(e).backgroundColor")=="rgb(255, 255, 255)")
                    check(f"{w} no fabricated breaking news",not page.locator("#nd-breaking").is_visible())
                    check(f"{w} country filter available",page.locator("#nd-country").count()==1)
                    check(f"{w} country in search toolbar",page.locator("#filters #nd-country").count()==1)
                    check(f"{w} full width news research",page.locator(".nd-layout > .nd-topic-desk").count()==1)
                    check(f"{w} compact primary categories",page.locator(".nd-tabs > .nd-tab").count()==7)
                    check(f"{w} news grid fits viewport",page.locator(".nd-layout").evaluate("(e)=>e.getBoundingClientRect().right<=innerWidth+1"))
                    check(f"{w} honest freshness status",not page.locator("#nd-freshness").is_visible())
                    check(f"{w} market contrast",page.locator(".nd-market-panel").evaluate("(e)=>getComputedStyle(e).backgroundColor")=="rgb(255, 255, 255)")
                    if w==1440:
                        boot=[]
                        def inspect_boot(route):
                            boot.append(page.evaluate("({shell:!!document.querySelector('.fx-public-boot'),header:getComputedStyle(document.querySelector('header')).visibility,footer:document.querySelector('footer').getBoundingClientRect().top,viewport:innerHeight})"))
                            intercept(route)
                        page.route("**/rest/v1/homepage_sections?*",inspect_boot)
                        page.reload(wait_until="domcontentloaded")
                        page.locator(".nd-enterprise .nd-latest").wait_for(timeout=25000)
                        page.unroute("**/rest/v1/homepage_sections?*",inspect_boot)
                        check(f"{w} initial public header visible and shell reserved",any(x["shell"] and x["header"]=="visible" and x["footer"]>=x["viewport"] for x in boot),boot)
                        check(f"{w} public boot removed after route",page.locator(".fx-public-boot").count()==0)
                        check(f"{w} news search placeholder contrast",page.locator(".nd-search input").evaluate("(e)=>getComputedStyle(e,'::placeholder').color")=="rgb(82, 97, 117)")
                if name=="promotions":
                    check(f"{w} promotions shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} promotions shared shell",page.locator(".pm-enterprise.bd-enterprise").count()==1)
                    check(f"{w} promotions no market widgets",page.locator("#nd-market,#nd-calendar").count()==0)
                    check(f"{w} promotions honest empty state",page.locator(".pm-empty h3").inner_text()=="No current offers recorded")
                    page.locator("#pm-search").fill("unmatched")
                    page.locator("#pm-reset").click()
                    check(f"{w} promotions reset",page.locator("#pm-search").input_value()=="")
                    check(f"{w} promotions category controls",page.locator("[data-pm-kind]").count()==8)
                    page.locator('[data-pm-kind="cashback"]').click()
                    check(f"{w} promotion category active",page.locator('[data-pm-kind="cashback"]').get_attribute("aria-pressed")=="true")
                    page.locator("#pm-state").select_option("ended")
                    check(f"{w} ended records separate",page.locator(".pm-empty h3").inner_text()=="No ended records available")
                    page.locator("#pm-reset").click()
                    check(f"{w} category and state reset",page.locator('[data-pm-kind="all"]').get_attribute("aria-pressed")=="true" and page.locator("#pm-state").input_value()=="current")
                if name=="regulation":
                    check(f"{w} regulator organizations",page.locator(".rs-regulator").count()==21)
                    check(f"{w} official links",page.locator(".rs-reg-link a").count()==29)
                    check(f"{w} shared regulation navigation",page.locator(".hp-nav-toggle").count()==5)
                    page.locator('[data-rs-type="warning"]').click()
                    check(f"{w} warning filter",page.locator(".rs-reg-link a").count()==10)
                    page.locator("#rs-search").fill("Malaysia")
                    check(f"{w} country search",page.locator(".rs-regulator").count()==1)
                    page.locator("#rs-search").fill("")
                    page.locator('[data-rs-type="all"]').click()
                    page.locator("#rs-region").select_option("Europe")
                    check(f"{w} region filter",page.locator(".rs-regulator").count()==6)
                    page.locator("#rs-region").select_option("")
                    check(f"{w} guide initially collapsed",page.locator(".rs-guide[open]").count()==0)
                    check(f"{w} readable heading",page.locator(".rs-panel-heading h2").first.evaluate("(e)=>getComputedStyle(e).color")=="rgb(16, 30, 53)")
                    page.locator(".rs-guide summary").first.click()
                    page.locator("[data-rs-step]").first.check()
                    check(f"{w} checklist progress",page.locator("#rs-progress").inner_text()=="1 / 5")
                    page.locator("#rs-reset").click()
                    check(f"{w} checklist reset",page.locator("#rs-progress").inner_text()=="0 / 5")
                    page.locator("#rs-broker-results").get_by_text("Enter a broker name",exact=False).wait_for(timeout=15000)
                    page.locator("#rs-broker-search").fill("QA Broker 01")
                    check(f"{w} broker research",page.locator(".rs-broker-row").count()==1)
                    check(f"{w} source disclaimer",page.locator(".rs-broker-row").get_by_text("Record only · authorization not confirmed").count()==1)
                if name=="profile":
                    if w==1440:
                        pending=[]
                        def inspect_pending(route):
                            pending.append(page.evaluate("({shell:!!document.querySelector('.bp-loading-shell'),footer:document.getElementById('footer').getBoundingClientRect().top,viewport:innerHeight})"))
                            intercept(route)
                        page.route("**/rest/v1/brokers?*",inspect_pending)
                        page.reload(wait_until="domcontentloaded")
                        page.locator(".bp-reference .bp-hero").wait_for(timeout=25000)
                        page.unroute("**/rest/v1/brokers?*",inspect_pending)
                        check(f"{w} refresh loading shell reserves viewport",any(x["shell"] and x["footer"]>=x["viewport"] for x in pending),pending)
                        check(f"{w} refresh skeleton removed after load",page.locator(".bp-loading-shell").count()==0)
                    check(f"{w} profile shared navigation",page.locator(".hp-nav-toggle").count()==5)
                    check(f"{w} profile premium shell",page.locator(".bp-enterprise").count()==1)
                    check(f"{w} profile no news artwork", "news-screen" not in page.locator(".bp-hero").evaluate("(e)=>getComputedStyle(e).backgroundImage"))
                    check(f"{w} profile icon tabs",page.locator(".bp-tabs button svg").count()==10)
                    check(f"{w} profile chart intentionally absent",page.locator("#bp-market-chart,[data-bp-interval],iframe[src*='tradingview']").count()==0)
                    check(f"{w} four quick facts",page.locator(".bp-intel-stats>div").count()==4)
                    check(f"{w} broker intelligence sections",page.locator(".bp-intel-grid .bp-panel").count()==16)
                    check(f"{w} independent profile columns",page.locator(".bp-profile-columns>.bp-column").count()==3)
                    check(f"{w} differentiated profile sections",page.locator(".bp-tone-company,.bp-tone-regulation,.bp-tone-funding,.bp-tone-research").count()==4)
                    check(f"{w} distinct profile backgrounds",page.locator(".bp-tone-regulation").evaluate("(e)=>getComputedStyle(e).backgroundImage")!=page.locator(".bp-tone-company").evaluate("(e)=>getComputedStyle(e).backgroundImage"))
                    check(f"{w} compact missing field disclosure",page.locator(".bp-missing-details").count()>=1)
                    if w>=1200:
                        check(f"{w} horizontal profile actions",page.locator(".bp-hero-actions").evaluate("(e)=>getComputedStyle(e).display")== "flex")
                    page.locator(".bp-intel-more").filter(has=page.locator("summary",has_text="Trading cost calculator")).locator("summary").click()
                    cost=page.locator("[data-bp-cost]")
                    for k,v in [("lots","2"),("spread","0.8"),("pip","10"),("commission","7")]: cost.locator("[name="+k+"]").fill(v)
                    cost.get_by_role("button",name="Calculate cost").click()
                    check(f"{w} cost calculator","$30.00" in cost.locator("output").inner_text())
                    page.get_by_text("Leverage & margin calculator",exact=True).click()
                    margin=page.locator("[data-bp-margin]")
                    margin.locator("[name=notional]").fill("100000")
                    margin.locator("[name=leverage]").fill("100")
                    margin.get_by_role("button",name="Estimate margin").click()
                    check(f"{w} margin calculator","$1,000.00" in margin.locator("output").inner_text())
                    page.get_by_text("Country availability checker",exact=True).click()
                    country=page.locator("[data-bp-country]")
                    country.locator("input").fill("QA Region")
                    country.get_by_role("button",name="Check record").click()
                    check(f"{w} recorded country","Published country entry" in country.locator("output").inner_text())
                    country.locator("input").fill("Unknown country")
                    country.get_by_role("button",name="Check record").click()
                    check(f"{w} missing country not treated as ban","does not prove ineligibility" in country.locator("output").inner_text())
                    check(f"{w} profile sharing actions",page.locator(".bp-profile-tools [data-bp-tool]").count()==3)
                    check(f"{w} single rating summary",page.locator(".bp-rating").count()==0)
                    page.locator(".bp-profile-tools summary").click()
                    check(f"{w} compact action menu",page.locator(".bp-profile-tools").get_attribute("open") is not None)
                    page.locator(".bp-profile-tools summary").click()
                    check(f"{w} profile FAQ",page.locator(".bp-faq").count()==5)
                    check(f"{w} actual published platform",page.locator(".bp-panel-screen .bp-intel-tiles").get_by_text("MT4",exact=True).count()==1)
                    check(f"{w} account table",page.locator(".bp-intel-grid .bp-table tbody").get_by_text("Standard",exact=True).count()==1)
                    standard=page.locator(".bp-intel-grid .bp-table tbody tr").filter(has_text="QA Entity A")
                    pro=page.locator(".bp-intel-grid .bp-table tbody tr").filter(has_text="QA Entity B")
                    check(f"{w} scoped account terms",standard.count()==1 and "USD 123" in standard.inner_text() and "0.7 pips" in standard.inner_text() and "USD 4 per lot" in standard.inner_text())
                    check(f"{w} conflicting and historical values withheld",pro.count()==1 and "USD 456" in pro.inner_text() and pro.get_by_text("Not established",exact=True).count()==2 and "USD 999" not in pro.inner_text())
                    check(f"{w} scoped funding visible","USD 12" in page.locator(".bp-tone-funding").inner_text() and "Two working days" in page.locator(".bp-tone-funding").inner_text())
                    page.locator(".bp-tabs [data-pp-tab=fees]").click()
                    check(f"{w} scoped trading details","1:30" in page.locator("#pp-content").inner_text() and "Conflicting evidence" in page.locator("#pp-content").inner_text() and "Historical" in page.locator("#pp-content").inner_text())
                    page.locator(".bp-tabs [data-pp-tab=overview]").click()
                    page.get_by_text("Company, support, education & partnerships",exact=True).click()
                    check(f"{w} optional details",page.locator(".bp-intel-more").filter(has=page.locator("summary",has_text="Company, support, education & partnerships")).get_attribute("open") is not None)
                    page.locator(".bp-tabs [data-pp-tab=regulation]").click()
                    check(f"{w} profile licence evidence",page.locator(".pp-reg-row").count()==1)
                    page.locator(".bp-tabs [data-pp-tab=sources]").click()
                    check(f"{w} profile source tab",page.locator("#pp-content h2").first.inner_text()=="Official Source Evidence")
                    page.locator(".bp-tabs [data-pp-tab=accounts]").click()
                    check(f"{w} account tab",page.locator("#pp-content h2").first.inner_text()=="Account Types")
                    page.locator(".bp-tabs [data-pp-tab=overview]").click()
                    check(f"{w} overview",page.locator(".bp-overview-top").count()==1)
                    page.locator("#pp-save").click()
                    check(f"{w} save",page.locator("#pp-save").get_attribute("aria-pressed")=="true")
                    if w==1440:
                        page.goto(BASE+"/pages/#/brokers/qa-broker-02",wait_until="domcontentloaded")
                        page.locator(".bp-reference .bp-hero").wait_for(timeout=25000)
                        check("legacy schema profile fallback",page.locator(".bp-hero h1").inner_text()=="QA Broker 02" and page.locator(".bp-intel-grid .bp-table tbody").get_by_text("Standard",exact=True).count()==1 and "USD 123" not in page.locator(".bp-intel-grid .bp-table tbody").inner_text())
            except Exception as e:
                check(f"{w} {name} render",False,str(e))
                try: page.screenshot(path=str(OUT/f"{w}-{name}-failure.png"),full_page=True)
                except Exception: pass
        migrated=["/market-intelligence","/market-briefing","/currency-strength","/currency-correlation","/market-volatility","/cot-reports","/market-sentiment","/central-banks","/economic-data","/forex-heatmap","/why-market-moving","/smart-market-radar","/before-you-trade","/trading-tools","/trading-sessions","/partnerships","/ib-directory","/partnership-compare","/academy","/glossary","/community","/free-tools","/free-tools/banner-prompts","/free-tools/video-scripts","/about","/privacy","/terms","/disclaimer","/advertise","/contact","/newsletter","/markets/eurusd","/markets/gbpusd","/markets/usdjpy","/markets/audusd","/markets/usdcad","/markets/usdchf","/markets/nzdusd","/markets/gbpjpy","/markets/xauusd","/markets/xagusd","/markets/wti","/markets/brent","/markets/natgas","/markets/btcusd","/markets/ethusd","/markets/solusd","/markets/bnbusd","/markets/dxy","/markets/sp500","/markets/nasdaq","/markets/aapl","/markets/nvda","/markets/us30","/markets/dax","/trading-tools/pip","/trading-tools/position-size","/trading-tools/margin","/trading-tools/profit","/trading-tools/risk-reward","/trading-tools/compounding","/trading-tools/ib-commission","/trading-tools/cashback","/trading-tools/swap","/trading-tools/spread","/trading-tools/drawdown","/trading-tools/fibonacci","/trading-tools/pivot","/trading-tools/currency-converter","/trading-tools/leverage","/trading-tools/trading-cost","/trading-tools/break-even","/trading-tools/recovery","/trading-tools/partial-close","/trading-tools/portfolio-risk","/trading-tools/position-management"] if w==1440 else ["/market-intelligence","/currency-correlation","/central-banks","/markets/xauusd","/trading-tools","/trading-tools/position-size","/partnerships","/academy","/free-tools","/privacy"]
        for path in migrated:
            try:
                page.goto(BASE+"/pages/#"+path,wait_until="domcontentloaded")
                page.locator(".fx-enterprise-page .fx-page-banner h1").wait_for(state="visible",timeout=20000)
                check(f"{w} {path} shared shell",page.locator(".hp-nav-toggle").count()==5 and page.locator(".hp-footer").count()==1)
                check(f"{w} {path} migrated page",page.locator(".fx-enterprise-page").count()==1 and page.locator(".fx-page-banner h1").inner_text() not in ["Page not found","Unable to open page","Account service unavailable"])
                check(f"{w} {path} containment",page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"))
                if path=="/trading-tools/position-size":
                    check(f"{w} calculator result preserved",page.locator("#calc-output .calc-value").count()>0)
                if path=="/market-intelligence":
                    check(f"{w} observation selector preserved",page.locator("#fx-intel-window").count()==1)
            except Exception as e:
                check(f"{w} {path} migration render",False,str(e))
        # Dedicated account fixtures: isolated browser-side SDK, no actual accounts or writes.
        for role in ("member","administrator"):
            authctx=browser.new_context(viewport={"width":w,"height":900},reduced_motion="reduce")
            authctx.route("**/*",intercept)
            fixture_js="""window.supabase={createClient(){const user={id:'qa-user',email:'qa@example.invalid'};const session={user};return {auth:{getSession:async()=>({data:{session}}),getUser:async()=>({data:{user}}),onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}})},from(table){const profile={id:user.id,full_name:'QA Member',email:user.email,status:'active'};const data=table==='profiles'?[]:table==='user_roles'?[{role_key:ROLE}]:[];let single=false,chain;chain=new Proxy({}, {get(_,key){if(key==='then')return (resolve,reject)=>Promise.resolve({data:single&&table==='profiles'?profile:data,error:null,count:0}).then(resolve,reject);if(key==='maybeSingle'||key==='single')return ()=>{single=true;return chain;};return ()=>chain;}});return chain;}}}};""".replace("ROLE",json.dumps(role))
            authctx.route("**/supabase-js@*/dist/umd/supabase.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=fixture_js))
            ap=authctx.new_page()
            ae=[]
            ap.on("pageerror",lambda e:ae.append(str(e)))
            try:
                ap.goto(BASE+"/pages/#"+("/admin/overview" if role=="administrator" else "/dashboard"),wait_until="domcontentloaded")
                ap.locator(".ws-enterprise .ws-main").wait_for(state="visible",timeout=20000)
                check(f"{w} {role} workspace shell",ap.locator(".ws-admin-enterprise" if role=="administrator" else ".ws-member-enterprise").count()==1)
                check(f"{w} {role} navigation groups",ap.locator(".ws-nav-heading").count()==5)
                check(f"{w} {role} workspace containment",ap.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"))
                check(f"{w} {role} readable light cards",ap.locator(".ws-panel").first.evaluate("(e)=>getComputedStyle(e).backgroundColor")=="rgb(255, 255, 255)")
                if w<=960:
                    ap.locator("[data-ws-menu]").click()
                    check(f"{w} {role} mobile menu opens",ap.locator("#ws-navigation").is_visible() and ap.locator("[data-ws-menu]").get_attribute("aria-expanded")=="true")
                    ap.keyboard.press("Escape")
                    check(f"{w} {role} mobile menu closes",not ap.locator("#ws-navigation").is_visible())
                if role=="member":
                    ap.goto(BASE+"/pages/#/admin/overview",wait_until="domcontentloaded")
                    ap.get_by_role("heading",name="Access denied",exact=True).wait_for(timeout=20000)
                    check(f"{w} non-admin cannot open admin",ap.locator(".ws-admin-enterprise").count()==0)
                check(f"{w} {role} no page exceptions",not ae,ae)
            except Exception as e:
                check(f"{w} {role} workspace acceptance",False,str(e))
            finally:
                authctx.close()
        check(f"{w} no page exceptions",not errors,errors)
        ctx.close()
    browser.close()
report={"fixture_only":True,"widths":WIDTHS,"captures":len(list(OUT.glob("*.png"))),"checks":results,"failures":[r for r in results if not r["passed"]]}
(OUT/"report.json").write_text(json.dumps(report,indent=2))
print(json.dumps({"captures":report["captures"],"checks":len(results),"failures":report["failures"]}))
if report["failures"] or report["captures"]!=len(WIDTHS)*9: sys.exit(1)
