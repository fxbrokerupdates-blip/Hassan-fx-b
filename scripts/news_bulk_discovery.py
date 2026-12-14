"""Zero-secret, bounded discovery and validation. Never converts discovery into permission."""
import argparse
import concurrent.futures
import datetime as dt
import email.utils
import http.client
import ipaddress
import json
import re
import socket
import ssl
import time
import urllib.parse
import xml.etree.ElementTree as ET
from html.parser import HTMLParser

MAX_BYTES=2_000_000
UA="FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)"
OFFICIAL=[
    {"organization":"Federal Reserve","url":"https://www.federalreserve.gov/feeds/press_monetary.xml","rights":"https://www.federalreserve.gov/disclaimer.htm","collection_approved":True,"article_hosts":["federalreserve.gov","www.federalreserve.gov"]},
    {"organization":"BEA","url":"https://apps.bea.gov/rss/rss.xml","rights":"https://www.bea.gov/help/faq/147","collection_approved":True,"article_hosts":["bea.gov","www.bea.gov","apps.bea.gov"]},
    {"organization":"EIA","url":"https://www.eia.gov/rss/todayinenergy.xml","rights":"https://www.eia.gov/about/copyrights_reuse.php","collection_approved":True,"article_hosts":["eia.gov","www.eia.gov"]},
    # These exact endpoints have verified scoped rights and successful direct collection in development.
    {"organization":"Bank of Canada","url":"https://www.bankofcanada.ca/content_type/press-releases/feed/","rights":"https://www.bankofcanada.ca/terms/","collection_approved":True,"article_hosts":["bankofcanada.ca","www.bankofcanada.ca"]},
    {"organization":"Central Bank of Ireland","url":"https://www.centralbank.ie/feeds/news-media-feed","rights":"https://www.centralbank.ie/fns/re-use-of-public-sector-information","collection_approved":True,"article_hosts":["centralbank.ie","www.centralbank.ie"]},
    {"organization":"Sveriges Riksbank","url":"https://www.riksbank.se/en-gb/rss/notices/","rights":"https://www.riksbank.se/en-gb/about-the-riksbank/about-the-website/open-data--information-available-for-re-use/","collection_approved":True,"article_hosts":["riksbank.se","www.riksbank.se"]},
    {"organization":"New Zealand Treasury","url":"https://www.treasury.govt.nz/feeds/data-charts","rights":"https://www.treasury.govt.nz/copyright-and-licensing","collection_approved":True,"article_hosts":["treasury.govt.nz","www.treasury.govt.nz"]},
]
def url_parts(url):
    p=urllib.parse.urlsplit(url)
    if p.scheme!="https" or not p.hostname or p.username or p.password or p.port not in (None,443) or p.fragment or len(url)>2048:
        raise ValueError("HTTPS public URL required")
    if not re.fullmatch(r"[a-z0-9.-]+",p.hostname) or "." not in p.hostname or p.hostname.endswith((".local",".internal",".localhost")):
        raise ValueError("Unsafe hostname")
    try: ipaddress.ip_address(p.hostname)
    except ValueError: pass
    else: raise ValueError("Literal addresses not allowed")
    return p

def public_address(value):
    ip=ipaddress.ip_address(value)
    return ip.is_global and not (ip.is_multicast or ip.is_reserved or ip.is_loopback or ip.is_link_local or ip.is_unspecified)

class PinnedHTTPS(http.client.HTTPSConnection):
    def connect(self):
        addresses=socket.getaddrinfo(self.host,443,type=socket.SOCK_STREAM)
        ips=sorted({a[4][0] for a in addresses})
        if not ips or not all(public_address(ip) for ip in ips):
            raise ValueError("Private, reserved, or unresolved DNS")
        # Pin the address we actually validated; preserve TLS SNI and hostname verification.
        last=None
        for ip in ips:
            try:
                sock=socket.create_connection((ip,443),timeout=self.timeout)
                try: self.sock=self._context.wrap_socket(sock,server_hostname=self.host)
                except Exception: sock.close();raise
                return
            except OSError as exc: last=exc
        raise OSError("Public endpoint unreachable") from last

def fetch(url,headers=None):
    p=url_parts(url)
    c=PinnedHTTPS(p.hostname,443,timeout=5,context=ssl.create_default_context())
    start=time.monotonic()
    try:
        path=urllib.parse.urlunsplit(("", "", p.path or "/",p.query,""))
        c.request("GET",path,headers={"User-Agent":UA,"Accept":"application/rss+xml, application/atom+xml, application/json, text/html, text/plain;q=0.8",**(headers or {})})
        r=c.getresponse()
        status=r.status
        if 300<=status<400 and status!=304:
            return status,{},b"" # No redirects, including cross-origin redirects.
        meta={k.lower():v for k,v in r.getheaders()}
        if status!=200:return status,meta,b""
        if int(meta.get("content-length","0"))>MAX_BYTES:raise ValueError("Response exceeds quota")
        out=bytearray()
        while True:
            if time.monotonic()-start>12:raise TimeoutError("Total request deadline")
            chunk=r.read(min(65536,MAX_BYTES+1-len(out)))
            if not chunk:break
            out.extend(chunk)
            if len(out)>MAX_BYTES:raise ValueError("Response exceeds quota")
        return status,meta,bytes(out)
    finally:c.close()

def robots_rules(text,url,agent="FXBrokerUpdatesBot"):
    # RFC 9309 longest matching rule; match the most specific agent group.
    groups=[];agents=[];rules=[];directives=False
    for line in text.splitlines():
        line=line.split("#",1)[0].strip()
        if ":" not in line:continue
        key,value=(v.strip() for v in line.split(":",1));key=key.lower()
        if key=="user-agent":
            if directives:groups.append((agents,rules));agents=[];rules=[];directives=False
            agents.append(value.lower())
        elif agents and key in ("allow","disallow","crawl-delay","request-rate"):
            rules.append((key,value));directives=True
    if agents:groups.append((agents,rules))
    candidates=[(max((len(a) if a!="*" else 0 for a in agents if a=="*" or a and a in agent.lower()),default=-1),rules) for agents,rules in groups]
    best=max((n for n,_ in candidates),default=-1)
    if best<0:return True
    selected=[r for n,rules in candidates if n==best for r in rules]
    if any(k in ("crawl-delay","request-rate") and v for k,v in selected):return False
    p=url_parts(url);path=p.path or "/";path+=("?" + p.query) if p.query else ""
    def norm(s):
        return re.sub(r"%([0-9a-fA-F]{2})",lambda m:chr(int(m[1],16)) if chr(int(m[1],16)) in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~" else m[0].upper(),s)
    path=norm(path);matches=[]
    for k,v in selected:
        if k not in ("allow","disallow") or not v:continue
        v=norm(v);end=v.endswith("$");raw=v[:-1] if end else v
        pattern="^"+".*".join(re.escape(p) for p in raw.split("*"))+("$" if end else "")
        if re.search(pattern,path):matches.append((len(raw.replace("*","").encode("utf-8")),k=="allow"))
    return max(matches,default=(0,True))[1]

def robots_check(url):
    p=url_parts(url)
    code,_,body=fetch("https://"+p.hostname+"/robots.txt")
    if code==404:return True,"robots.txt HTTP 404"
    if code!=200:return False,"robots.txt HTTP "+str(code)
    allowed=robots_rules(body.decode("utf-8",errors="replace"),url)
    return allowed,"robots.txt permits path" if allowed else "robots.txt path or crawl-rate restriction"

def robots_allowed(url):return robots_check(url)[0]

class FeedLinks(HTMLParser):
    def __init__(self,base):
        super().__init__(convert_charrefs=True)
        self.base=base;self.links=[]
    def handle_starttag(self,tag,attrs):
        a=dict(attrs)
        if tag!="link" or "alternate" not in a.get("rel","").lower().split() or a.get("type","").lower() not in ("application/rss+xml","application/atom+xml","application/feed+json"):return
        url=urllib.parse.urljoin(self.base,a.get("href",""))
        try:
            if url_parts(url).hostname==url_parts(self.base).hostname and url not in self.links:self.links.append(url)
        except ValueError:pass

def discover(record):
    # The operator must explicitly review permission for automated website discovery.
    if record.get("discovery_permitted") is not True:return {"status":"permission_pending","organization":record["organization"]}
    url=record["website_url"]
    if not robots_allowed(url):return {"status":"robots_restricted","organization":record["organization"]}
    status,_,body=fetch(url)
    if status!=200:return {"status":"unavailable","http_status":status,"organization":record["organization"]}
    p=FeedLinks(url);p.feed(body.decode("utf-8",errors="replace"))
    return {"status":"discovered","organization":record["organization"],"endpoints":p.links[:5]}

def parse_date(value):
    if not value:return None
    try:
        d=dt.datetime.fromisoformat(value.replace("Z","+00:00"))
    except ValueError:
        try:d=email.utils.parsedate_to_datetime(value)
        except (ValueError,TypeError,OverflowError):return None
    if d.tzinfo is None:return None
    return d.astimezone(dt.timezone.utc)

def parse_feed(body,article_hosts,now=None):
    now=now or dt.datetime.now(dt.timezone.utc)
    if len(body)>MAX_BYTES or re.search(br"<!\s*(DOCTYPE|ENTITY)",body,re.I):raise ValueError("Unsafe feed")
    rows=[]
    if body.lstrip().startswith(b"{"):
        data=json.loads(body)
        if not isinstance(data,dict) or not isinstance(data.get("items"),list):raise ValueError("Invalid JSON Feed")
        rows=[(x.get("title"),x.get("url"),x.get("date_published")) for x in data["items"][:100] if isinstance(x,dict)]
    else:
        root=ET.fromstring(body)
        local=lambda tag:tag.rsplit("}",1)[-1]
        if local(root.tag).lower() not in ("rss","feed","rdf"):raise ValueError("Unsupported feed")
        def val(item,names):
            for e in item:
                if local(e.tag) in names:
                    return "".join(e.itertext()).strip()
            return None
        for item in [x for x in root.iter() if local(x.tag) in ("item","entry")][:100]:
            link=next((e.get("href") for e in item if local(e.tag)=="link" and e.get("href") and e.get("rel","alternate")=="alternate"),None) or val(item,{"link"})
            rows.append((val(item,{"title"}),link,val(item,{"pubDate","published","date"})))
    out={};duplicates=0
    for title,url,published in rows:
        if not all(isinstance(x,str) for x in (title,url,published)):continue
        title=" ".join(title.split())
        if not 3<=len(title)<=300:continue
        try:
            p=url_parts(url.split("#",1)[0])
            if p.hostname not in article_hosts:continue
        except ValueError:continue
        d=parse_date(published)
        if not d or not now-dt.timedelta(days=30)<=d<=now+dt.timedelta(minutes=5):continue
        query=urllib.parse.urlencode([(k,v) for k,v in urllib.parse.parse_qsl(p.query,keep_blank_values=True) if not k.lower().startswith("utm_") and k.lower() not in ("gclid","fbclid")])
        key=urllib.parse.urlunsplit(("https",p.hostname,p.path or "/",query,""))
        if key in out:duplicates+=1;continue
        out[key]={"title":title,"url":key,"published":d.isoformat()}
    return list(out.values()),duplicates

def verify(record):
    url=record["url"]
    if record.get("collection_approved") is not True or not record.get("rights"):return {"status":"permission_pending","organization":record["organization"]}
    allowed,reason=robots_check(url)
    if not allowed:return {"status":"robots_restricted","organization":record["organization"],"reason":reason}
    start=time.monotonic()
    status,meta,body=fetch(url)
    result={"organization":record["organization"],"url":url,"http_status":status,"bytes":len(body),"elapsed_ms":round((time.monotonic()-start)*1000)}
    if status!=200:return result|{"status":"restricted" if status in (401,403,429) else "unavailable"}
    items,duplicates=parse_feed(body,record["article_hosts"])
    return result|{"status":"verified" if items else "no_current_items","valid_items":len(items),"duplicates":duplicates,"items":items,"etag":meta.get("etag"),"last_modified":meta.get("last-modified")}

def batch(records,fn,workers=4):
    if len(records)>250:raise ValueError("Maximum batch size is 250")
    def safe(record):
        try:return fn(record)
        except (ValueError,OSError,ET.ParseError,http.client.HTTPException) as e:return {"organization":record.get("organization"),"status":"failed","error":str(e)[:200]}
    # No simultaneous requests to the same host or organization.
    groups={}
    for row in records:groups.setdefault(row["organization"],[]).append(row)
    def group(rows):return [safe(row) for row in rows]
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(4,max(1,workers))) as pool:
        return [r for values in pool.map(group,groups.values()) for r in values]

if __name__=="__main__":
    ap=argparse.ArgumentParser();ap.add_argument("--output",default="news-source-evidence.json");ap.add_argument("--require-verified",type=int,default=0)
    args=ap.parse_args();result=batch(OFFICIAL,verify)
    # Output metadata only: not copied article bodies or credentials.
    with open(args.output,"w",encoding="utf-8") as f:json.dump(result,f,indent=2,ensure_ascii=False)
    print(json.dumps([{k:v for k,v in r.items() if k!="items"} for r in result],indent=2))
    if sum(r["status"]=="verified" for r in result)<args.require_verified:raise SystemExit("Live connection acceptance failed")
