"""V3 browser evidence from exact baseline and candidate builds; no live services."""
import json
import os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, TimeoutError as PlaywrightTimeout

BASE = "http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK") == "1"
assert os.environ.get("NEXT_PUBLIC_SUPABASE_URL") == "http://localhost:54321"
WIDTHS = (360, 390, 430, 768, 1024, 1280, 1440, 1920, 2560)
ROUTES = ("/", "/brokers", "/market-quotes", "/news", "/economic-calendar", "/trading-calculators", "/login")
MODE = os.environ["FX_V3_MODE"]
SHA = os.environ["FX_V3_APP_SHA"]
if MODE == "before":
    assert SHA == "71f4127a6821a296e55e07bf3a496f6516468299"
else:
    assert SHA == os.environ["GITHUB_SHA"]
OUT = Path(os.environ["FX_V3_ARTIFACTS"]) / MODE
OUT.mkdir(parents=True, exist_ok=True)
failures, records, supplemental = [], [], []

def route_guard(route):
    url = urlparse(route.request.url)
    if url.scheme in ("http", "https") and url.hostname not in ("localhost", "127.0.0.1"):
        route.abort()
    else:
        route.continue_()

def check(ok, width, route, reason):
    if not ok:
        failures.append((width, route, reason))

AUDIT = """() => {
  const visible = e => !!e.getClientRects().length && e.checkVisibility({checkOpacity:true,checkVisibilityCSS:true,contentVisibilityAuto:true}) && (!e.closest('details:not([open])') || !!e.closest('summary'));
  const all = s => [...document.querySelectorAll(s)].filter(visible);
  const name = e => (e.getAttribute('aria-label') || (e.getAttribute('aria-labelledby') || '').split(/ +/).map(id=>document.getElementById(id)?.textContent || '').join(' ').trim() || e.innerText || [...(e.labels || [])].map(x=>x.innerText).join(' ') || e.getAttribute('title') || e.getAttribute('alt') || e.querySelector('img[alt],svg title')?.textContent || e.querySelector('img[alt]')?.alt || '').trim();
  const unnamed = all('button:not([disabled]),[role=button],input:not([type=hidden]):not([disabled]),select:not([disabled]),textarea:not([disabled])').filter(e=>!name(e) && !e.getAttribute('placeholder') && !['submit','reset'].includes(e.type)).map(e=>({tag:e.tagName,type:e.type||'',id:e.id||'',role:e.getAttribute('role')||''}));
  const colors = c => c.match(/[\\d.]+/g)?.map(Number);
  const lum = rgb => rgb.slice(0,3).map(x=>x/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4).reduce((a,x,i)=>a+x*[.2126,.7152,.0722][i],0);
  const contrast = [];
  // Only test unambiguous opaque text/surface pairs. Gradients and translucent layers require visual review.
  for(const e of all('.btn-gold,.fx-v2-panel-head h2,.table-clean th,.input,.fx-v2-panel .fx-up,.fx-v2-panel .fx-down')){
    if(!e.innerText.trim() && !('value' in e)) continue;
    const fg = colors(getComputedStyle(e).color);
    let bg = null;
    for(let x=e;x;x=x.parentElement){
      const s=getComputedStyle(x), c=colors(s.backgroundColor);
      if(s.backgroundImage!=='none' || s.opacity!=='1') break;
      if(c && (c.length===3 || c[3]===1)){bg=c;break;}
      if(c && c[3]>0) break;
    }
    if(!fg || !bg || (fg.length===4 && fg[3]!==1)) continue;
    const a=lum(fg), b=lum(bg), ratio=(Math.max(a,b)+.05)/(Math.min(a,b)+.05);
    const s=getComputedStyle(e), size=parseFloat(s.fontSize), large=size>=24 || (size>=18.67 && parseInt(s.fontWeight)>=700);
    contrast.push({tag:e.tagName,ratio:Number(ratio.toFixed(2)),pass:ratio>=(large?3:4.5)});
  }
  const chart = all('.recharts-responsive-container,.fx-pro-chart,iframe[title*="chart" i]').map(e=>({width:Math.round(e.getBoundingClientRect().width),height:Math.round(e.getBoundingClientRect().height)}));
  const controls = all('button,a,[role=tab],input:not([type=hidden]),select,textarea,summary').filter(e=>e.matches('.btn-gold,.btn-outline,.input,[role=tab]')).map(e=>({tag:e.tagName,height:Math.round(e.getBoundingClientRect().height),width:Math.round(e.getBoundingClientRect().width)}));
  return {width:document.documentElement.clientWidth,scrollWidth:Math.max(document.documentElement.scrollWidth,document.body.scrollWidth),
    overflowCandidates:all("body *").filter(e=>{const b=e.getBoundingClientRect();return b.right>innerWidth+2 && !e.closest(".overflow-x-auto,.fx-scroll-region")}).slice(0,12).map(e=>({tag:e.tagName,cls:typeof e.className==="string"?e.className.slice(0,140):"",right:Math.round(e.getBoundingClientRect().right)})),
    navy:getComputedStyle(document.documentElement).getPropertyValue('--fx-v3-navy').trim(),
    gold:getComputedStyle(document.documentElement).getPropertyValue('--fx-v3-gold').trim(),
    lang:document.documentElement.lang,main:!!document.querySelector('main,[role=main],#main'),
    heading:all('h1').length,unnamed,contrast,chart,controls,
    dott:all('.fx-v2-partner-dott_plus,.fx-partner-feature').length,
    legal:all('a[href="/disclaimer"],a[href="/legal"],a[href="/terms"],a[href="/privacy"]').length,
    components:Object.fromEntries(['button','[role=tab]','[aria-current=page]','select','input','[role=dialog]','dialog','[role=tooltip]','[title]','[role=status]','[role=alert]','.skeleton','[aria-busy=true]','table','[aria-label*="pagination" i]'].map(s=>[s,all(s).length]))};
}"""

def capture(page, width, route, kind):
    slug = route.strip("/").replace("/", "-") or "home"
    label = f"{width}-{slug}"
    try:
        response = page.goto(BASE + route, wait_until="domcontentloaded", timeout=45000)
        page.locator("body").wait_for()
        page.evaluate("document.fonts.ready")
        page.wait_for_load_state("networkidle", timeout=15000)
        page.evaluate("""async () => { await Promise.all([...document.images].filter(e=>e.getBoundingClientRect().top<innerHeight && e.getBoundingClientRect().bottom>0).map(e=>e.decode().catch(()=>{}))); }""")
        consent = page.get_by_role("button", name="Essential only", exact=True)
        if route == "/":
            try:
                consent.wait_for(state="visible", timeout=3000)
            except PlaywrightTimeout:
                pass
        if consent.is_visible():
            consent.click()
            consent.wait_for(state="hidden")
        result = page.evaluate(AUDIT)
        result.update(route=route, viewport=width, kind=kind, status=response.status if response else 0, final_path=urlparse(page.url).path)
        page.screenshot(path=str(OUT / f"{label}.png"), animations="disabled", timeout=30000)
        (records if kind == "public" else supplemental).append(result)
        check(response and response.ok and result["final_path"] == route, width, route, "HTTP failure or unexpected redirect")
        if MODE == "after":
            check(result["width"] == width, width, route, "incorrect viewport")
            check(result["scrollWidth"] <= result["width"] + 2, width, route, f"page overflow: {result['scrollWidth']}")
            check(result["navy"].lower() == "#101e35" and result["gold"].lower() == "#c6a15b", width, route, "tokens absent")
            check(bool(result["lang"]), width, route, "missing document language")
            check(not result["unnamed"], width, route, f"potential unnamed controls: {result['unnamed'][:8]}")
            check(all(x["pass"] for x in result["contrast"]), width, route, f"opaque surface contrast: {[x for x in result['contrast'] if not x['pass']][:8]}")
            check(route == "/" or not result["dott"], width, route, "Dott Plus promotion outside homepage")
            if route in ("/", "/brokers", "/market-quotes", "/news", "/economic-calendar", "/trading-calculators"):
                check(result["legal"] > 0, width, route, "missing visible legal navigation")
            page.keyboard.press("Tab")
            focus = page.evaluate("""() => {
              const e=document.activeElement,s=getComputedStyle(e);
              return {tag:e.tagName,visible:e.matches(':focus-visible'),indicator:(s.outlineStyle!=='none'&&parseFloat(s.outlineWidth)>=1)||s.boxShadow!=='none'};
            }""")
            result["keyboard"] = focus
            result["keyboard"]["target"] = page.evaluate("document.activeElement.getAttribute(\"href\") || document.activeElement.tagName")
            check(focus["tag"] not in ("BODY","HTML") and focus["visible"] and focus["indicator"], width, route, "first keyboard focus is not visibly indicated")
            if width <= 430 and route == "/admin/r/brokers":
                region = page.get_by_role("region", name="Broker Directory records")
                check(region.is_visible(), width, route, "admin broker scroll region missing")
                table = region.locator("table")
                check(table.bounding_box()["width"] >= 680, width, route, "admin table columns compressed")
                check(region.evaluate("(e) => e.scrollWidth > e.clientWidth && getComputedStyle(e).overflowX === 'auto'"), width, route, "admin table lacks contained horizontal scrolling")
                check(region.get_attribute("tabindex") == "0", width, route, "admin table scroll region not keyboard focusable")
            if width <= 430 and route == "/trading-calculators":
                account = page.get_by_label("Account balance", exact=True)
                check(account.is_visible() and account.bounding_box()["height"] >= 44, width, route, "calculator touch target below 44px")
    except Exception as exc:
        failures.append((width, route, str(exc)))

with sync_playwright() as p:
    browser = p.chromium.launch()
    for width in WIDTHS:
        context = browser.new_context(viewport={"width":width,"height":900},device_scale_factor=1,reduced_motion="reduce",service_workers="block")
        context.route("**/*", route_guard)
        page = context.new_page()
        for route in ROUTES:
            capture(page,width,route,"public")
        context.close()
    if MODE == "after":
        for kind, key, routes in (
            ("member","FX_DESKTOP_MEMBER_STATE",("/dashboard","/dashboard/calendar","/dashboard/notifications","/dashboard/tools")),
            ("admin","FX_DESKTOP_ADMIN_STATE",("/admin","/admin/r/brokers","/admin/settings")),
        ):
            assert Path(os.environ[key]).is_file(), "Disposable session missing"
            for width in (390,1440):
                context = browser.new_context(viewport={"width":width,"height":900},storage_state=os.environ[key],reduced_motion="reduce",service_workers="block")
                context.route("**/*",route_guard)
                page=context.new_page()
                for route in routes:
                    capture(page,width,route,kind)
                context.close()
    browser.close()
check(len(records)==63,0,"inventory",f"expected 63 public captures; got {len(records)}")
if MODE=="after":
    check(len(supplemental)==14,0,"inventory",f"expected 14 authenticated captures; got {len(supplemental)}")
(OUT / "results.json").write_text(json.dumps({"mode":MODE,"application_sha":SHA,"records":records,"supplemental":supplemental,"failures":failures},indent=2))
print(json.dumps({"mode":MODE,"application_sha":SHA,"captures":len(records),"authenticated_captures":len(supplemental),"failures":failures}))
if failures:
    raise SystemExit(1)
