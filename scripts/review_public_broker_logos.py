"""Read-only logo discovery. Never promotes candidates automatically."""
import concurrent.futures, hashlib, json, re, urllib.request, urllib.parse, urllib.robotparser, urllib.error, ssl, base64
from html.parser import HTMLParser
from pathlib import Path
UA = "FXBrokerUpdates-LogoResearch/1.0 (public editorial source discovery)"
MAX_BYTES=2_000_000
def safe_url(url):
    p=urllib.parse.urlsplit(url)
    return p.scheme=="https" and bool(p.hostname) and not p.username and not p.password and "." in p.hostname and p.port in (None,443)
def get(url,limit=MAX_BYTES):
    if not safe_url(url): raise ValueError("invalid public HTTPS source")
    req=urllib.request.Request(url,headers={"User-Agent":UA})
    with urllib.request.urlopen(req,timeout=9) as r:
        if not safe_url(r.geturl()): raise ValueError("invalid redirect")
        body=r.read(limit+1)
        if len(body)>limit: raise ValueError("size limit")
        return r.geturl(), r.headers.get_content_type(),body
class Scan(HTMLParser):
    def __init__(self):
        super().__init__();self.img=[];self.lic=[];self.inld=False;self.ld=[];self.scripts=[]
    def handle_starttag(self,tag,attrs):
        a=dict(attrs)
        if tag=="script" and a.get("type")=="application/ld+json":self.inld=True;self.ld=[]
        if tag=="img" and "logo" in " ".join(str(a.get(x,"")) for x in ("class","id","alt","src")).lower():
            if a.get("src"):self.img.append({"kind":"header_logo_candidate","src":a["src"],"alt":a.get("alt","")})
        if tag=="link" and "license" in a.get("rel","").lower():self.lic.append(a.get("href",""))
    def handle_data(self,d):
        if self.inld:self.ld.append(d)
    def handle_endtag(self,t):
        if t=="script" and self.inld:self.inld=False;self.scripts.append("".join(self.ld))
def logos(v):
    if isinstance(v,list):
        for x in v:yield from logos(x)
    elif isinstance(v,dict):
        typ=v.get("@type")
        if typ in ("Organization","Corporation","FinancialService","LocalBusiness") or isinstance(typ,list) and any(x in typ for x in ("Organization","Corporation","FinancialService")):
            u=v.get("logo")
            if isinstance(u,dict):u=u.get("url") or u.get("contentUrl")
            if isinstance(u,str):yield {"kind":"organization_logo_candidate","src":u,"alt":str(v.get("name",""))[:200]}
        if "@graph" in v:yield from logos(v["@graph"])
def scan(item):
    out={k:item[k] for k in ("slug","name","website","state")}
    if item["state"]!="pending_review":return out
    try:
        url=item["website"]
        if not safe_url(url):raise ValueError("invalid source URL")
        p=urllib.parse.urlsplit(url)
        robots_url=urllib.parse.urlunsplit((p.scheme,p.netloc,"/robots.txt","",""))
        robots=urllib.robotparser.RobotFileParser()
        try:
            _,_,raw=get(robots_url,200000);robots.parse(raw.decode("utf-8","replace").splitlines())
            if not robots.can_fetch(UA,url):raise ValueError("robots disallows source")
        except urllib.error.HTTPError as e:
            if e.code!=404:raise
        end,ct,body=get(url)
        if ct!="text/html":raise ValueError("source is not HTML")
        parser=Scan();parser.feed(body.decode("utf-8","replace"))
        found=[]
        for raw in parser.scripts:
            try:found.extend(logos(json.loads(raw)))
            except (ValueError,TypeError):pass
        found.extend(parser.img)
        unique={}
        for x in found:
            u=urllib.parse.urljoin(end,x["src"])
            if safe_url(u) and len(u)<2048:unique.setdefault(u,{**x,"src":u})
        out.update(source=end,candidates=list(unique.values())[:8],licenseLinks=parser.lic[:5],state="candidate_review_required" if unique else "no_candidate_found")
    except Exception as e:
        out.update(state="source_unavailable",reason=str(e)[:200])
    return out
items=json.loads(Path("research/live-broker-logo-review-inventory-2026-12-07.json").read_text())["records"]
with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:results=list(ex.map(scan,items))
Path("logo-review-output").mkdir(exist_ok=True)
Path("logo-review-output/candidates.json").write_text(json.dumps(results,indent=2))
for x in results: print("LOGO_REVIEW",json.dumps({k:v for k,v in x.items() if k!="candidates"}),len(x.get("candidates",[])),flush=True)
# Licensed historical icon: compare publisher-hosted bytes to recorded Commons checksum.
try:
    url="https://upload.wikimedia.org/wikipedia/commons/e/ec/ATFX_Global.png"
    _,ct,data=get(url,100000)
    assert ct=="image/png" and data[:8]==b"\x89PNG\r\n\x1a\n" and hashlib.sha1(data).hexdigest()=="5021264dce26ed63819d322005d1aa496a53f5d7"
    Path("logo-review-output/atfx-historical.png").write_bytes(data)
    print("ATFX_LICENSED_ICON_BASE64",base64.b64encode(data).decode(),flush=True)
except Exception as e:print("ATFX_ICON_RETRIEVAL_FAILED",str(e),flush=True)
print("REVIEW_SUMMARY",json.dumps({s:sum(x["state"]==s for x in results) for s in sorted({x["state"] for x in results})}),flush=True)
