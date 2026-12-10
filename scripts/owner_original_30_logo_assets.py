"""Isolated original-source logo collection for missing launch assets. No publication."""
import argparse, hashlib, io, json, re
from pathlib import Path
from urllib.parse import urlsplit, urljoin
import xml.etree.ElementTree as ET
from PIL import Image
from playwright.sync_api import sync_playwright
TARGETS = [["admirals","https://admiralmarkets.com/"],["avatrade","https://www.avatrade.com/"],["axi","https://www.axi.com/int"],["blackbull","https://blackbull.com/en/trading/instruments/forex/"],["cmc-markets","https://www.cmcmarkets.com/"],["etoro","https://www.etoro.com/"],["exness","https://www.exness.com/exness-in-the-media/"],["fbs","https://fbs.com/trading/specs/forex"],["forex-com","https://www.forex.com/en/"],["fp-markets","https://www.fpmarkets.com/"],["fusion-markets","https://fusionmarkets.com/Trading/Forex"],["fxcm","https://www.fxcm.com/markets/"],["fxpro","https://www.fxpro.com/"],["fxtm","https://www.fxtm.com/en/trading/accounts/"],["go-markets","https://www.gomarkets.com/en/markets/forex-cfds"],["hfm","https://www.hfm.com/"],["ic-markets","https://www.icmarkets.com.au/en/trading-accounts/overview"],["ig","https://www.ig.com/en"],["interactive-brokers","https://www.interactivebrokers.com/en/general/about/press-and-media.php"],["pepperstone","https://pepperstone.com/"],["plus500","https://cdn.plus500.com/Media/Logos/Responsive/45742/index.html?set=Logos_Plus500"],["swissquote","https://www.swissquote.com/en-ch/private/trade/products/forex"],["vantage","https://www.vantagemarkets.com/"],["xm","https://www.xm.com/"]]
CDNS = {"cdn.builder.io","au-images.contentstack.com","d33vw3iu5hs0zi.cloudfront.net","cdn.plus500.com","static-images.admiralmarkets.com","cdn-main.plus500.com","mma.prnewswire.com"}
IMAGE_FORMATS = {"PNG":"png","JPEG":"jpg","WEBP":"webp","GIF":"gif"}
SELECTOR = "header img, header svg, nav img, nav svg, a[href='/'] img, a[href='/'] svg, [class*='logo' i] img, [class*='logo' i] svg, img[alt*='logo' i], img[src*='logo' i], svg[class*='logo' i], svg[aria-label*='logo' i]"
Image.MAX_IMAGE_PIXELS=12000000
def host(url):
    p=urlsplit(url)
    if p.scheme!="https" or p.username or p.password or not p.hostname: raise ValueError("unsafe URL")
    return p.hostname.lower().removeprefix("www.")
def svg_check(data):
    if any(x in data.lower() for x in (b"<!doctype",b"<!entity")): raise ValueError("unsafe XML")
    root=ET.fromstring(data)
    if root.tag.split("}")[-1].lower()!="svg": raise ValueError("not SVG")
    for el in root.iter():
        if el.tag.split("}")[-1].lower() in {"script","foreignobject","image","iframe","object","embed","style","animate","set","audio","video"}: raise ValueError("unsafe or unsupported SVG element")
        for k,v in el.attrib.items():
            k=k.split("}")[-1].lower()
            if k.startswith("on") or (k=="href" and not v.startswith("#")): raise ValueError("external or active attribute")
            for ref in re.findall(r"url\(\s*['\"]?([^)'\"]+)",v,re.I):
                if not ref.startswith("#"): raise ValueError("external reference")
    return "svg"
def detect(data,ctype):
    if not 32<=len(data)<=2000000: raise ValueError("invalid size")
    if ctype=="image/svg+xml": return svg_check(data)
    if ctype not in {"image/png","image/jpeg","image/webp","image/gif"}: raise ValueError("unsupported type")
    with Image.open(io.BytesIO(data)) as im:
        ext=IMAGE_FORMATS.get(im.format)
        if not ext or im.width<32 or im.height<12 or im.width*im.height>12000000: raise ValueError("invalid raster dimensions")
        im.verify()
        return ext
def scan(page,slug,source,out):
    row={"slug":slug,"source":source,"publication_approved":False,"candidates":[],"skipped":[]}
    try:
        resp=page.goto(source,wait_until="domcontentloaded",timeout=18000)
        if not resp or resp.status>=400 or host(page.url)!=host(source):
            row.update(state="blocked_or_redirected",final_url=page.url);return row
        page.wait_for_timeout(750)
        nodes=page.locator(SELECTOR)
        if slug=="plus500": nodes=page.locator("svg")
        seen=set()
        for i in range(min(nodes.count(),80)):
            if len(row["candidates"])>=3:break
            try:
                el=nodes.nth(i)
                if not el.is_visible():continue
                m=el.evaluate("""e=>({tag:e.tagName.toLowerCase(),src:e.currentSrc||e.getAttribute('src'),alt:e.getAttribute('alt'),cls:e.getAttribute('class'),aria:e.getAttribute('aria-label'),parent:e.parentElement?.getAttribute('class'),label:e.parentElement?.getAttribute('aria-label'),w:e.getBoundingClientRect().width,h:e.getBoundingClientRect().height})""")
                label=json.dumps(m).lower()
                if not 32<=m["w"]<=800 or not 12<=m["h"]<=250:continue
                if slug!="plus500" and not ("logo" in label or slug.replace("-","") in re.sub(r"[^a-z0-9]","",label)):continue
                if re.search(r"cookie|consent|sponsor|partner|payment|regulator|social",label):continue
                if m["tag"]=="svg":
                    data=el.evaluate("e=>e.outerHTML").encode()
                    url=page.url;ctype="image/svg+xml";origin="inline_publisher_svg"
                else:
                    url=urljoin(page.url,m["src"] or "")
                    if host(url)!=host(source) and host(url) not in CDNS:
                        row["skipped"].append({"url":url,"reason":"unreviewed CDN origin"});continue
                    if url in seen:continue
                    seen.add(url)
                    res=page.request.get(url,timeout=10000,max_redirects=0)
                    if not res.ok: raise ValueError("HTTP "+str(res.status))
                    length=res.headers.get("content-length")
                    if length and int(length)>2000000:raise ValueError("response too large")
                    ctype=res.headers.get("content-type","").split(";")[0].strip().lower()
                    data=res.body();origin="original_publisher_image"
                ext=detect(data,ctype);digest=hashlib.sha256(data).hexdigest()
                if digest in seen:continue
                seen.add(digest)
                name=f"{slug}-{len(row['candidates'])+1}.{ext}"
                (out/name).write_bytes(data)
                row["candidates"].append({"file":name,"sha256":digest,"bytes":len(data),"asset_url":url,"origin":origin,"dimensions":{k:m[k] for k in ("w","h")},"publication_approved":False})
            except Exception as exc:
                if len(row["skipped"])<20:row["skipped"].append({"reason":str(exc)[:200]})
        row["state"]="candidate_pending_rights_and_visual_review" if row["candidates"] else "no_original_candidate"
    except Exception as exc:row.update(state="unavailable",reason=str(exc)[:200])
    return row
def main():
    ap=argparse.ArgumentParser();ap.add_argument("--shard",type=int,required=True);ap.add_argument("--output",type=Path,default=Path("logo-original-review"));a=ap.parse_args()
    assert len(TARGETS)==24 and len({x[0] for x in TARGETS})==24 and 0<=a.shard<6
    a.output.mkdir(exist_ok=True);results=[]
    with sync_playwright() as pw:
        browser=pw.chromium.launch()
        for slug,source in TARGETS[a.shard::6]:
            ctx=browser.new_context(viewport={"width":1440,"height":900},accept_downloads=False,service_workers="block")
            try:results.append(scan(ctx.new_page(),slug,source,a.output));print(slug,results[-1]["state"],len(results[-1]["candidates"]),flush=True)
            finally:ctx.close()
        browser.close()
    (a.output/"manifest.json").write_text(json.dumps(results,indent=2)+"\n")
if __name__=="__main__":main()
