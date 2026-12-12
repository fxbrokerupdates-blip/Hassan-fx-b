"""One-off CI validation of the existing private candidate queue. No source bodies exported."""
import collections, concurrent.futures, datetime, hashlib, json, os, re, time
import urllib.parse, urllib.request
from html.parser import HTMLParser
import news_bulk_discovery as base

BRIDGE="https://uunqgrxixpbahftmdigc.supabase.co/functions/v1/fx-news-probe-runner"
AUD="fx-news-probe-development-acceptance"
def call(op, payload=None):
    host_token=os.environ.get("FX_NEWS_HOST_TOKEN")
    if host_token:
        if not re.fullmatch(r"[a-f0-9]{64}",host_token):raise ValueError("Invalid dedicated host credential")
        req=urllib.request.Request("https://uunqgrxixpbahftmdigc.supabase.co/functions/v1/fx-news-probe-host",data=json.dumps({"op":op,"results":payload}).encode(),headers={"Authorization":"Bearer "+host_token,"Content-Type":"application/json"},method="POST")
        with urllib.request.urlopen(req,timeout=45) as res:return json.load(res)
    u=os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"]+"&audience="+urllib.parse.quote(AUD,safe="")
    req=urllib.request.Request(u,headers={"Authorization":"Bearer "+os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
    with urllib.request.urlopen(req,timeout=20) as res: token=json.load(res)["value"]
    req=urllib.request.Request(BRIDGE,data=json.dumps({"op":op,"results":payload}).encode(),headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"},method="POST")
    with urllib.request.urlopen(req,timeout=45) as res:return json.load(res)

def host(s):return base.url_parts(s).hostname.removeprefix("www.")
def safe(s,d):
    p=base.url_parts(s)
    if p.port is not None or host(s)!=d or re.search(r"[<>\s@\\]",s) or p.hostname.endswith((".test",".invalid",".example")):raise ValueError("unsafe")
    return s
class Links(HTMLParser):
    def __init__(self,url,d):
        super().__init__(convert_charrefs=True);self.url=url;self.d=d;self.feeds=set();self.policies=set()
    def handle_starttag(self,tag,attrs):
        if tag not in ("a","link"):return
        a=dict(attrs)
        try:
            v=urllib.parse.urljoin(self.url,a.get("href") or "").split("#",1)[0]
            safe(v,self.d);p=base.url_parts(v).path.lower()
        except (ValueError,TypeError):return
        if (tag=="link" and "alternate" in (a.get("rel") or "").lower().split() and (a.get("type") or "").lower() in ("application/rss+xml","application/atom+xml","application/feed+json")) or (re.search("rss|atom|feed",p) and re.search(r"\.(xml|rss|atom)$",p)):
            if len(self.feeds)<12:self.feeds.add(v)
        if re.search(r"copyright|terms-of-use|terms-and-conditions|legal-notice|website-policy|disclaimer|licen[cs]e|/legal/?$",p):
            if len(self.policies)<12:self.policies.add(v)
def retry(meta):
    v=meta.get("retry-after","")
    try:return min(2147483647,max(0,int(v)))
    except (ValueError,TypeError):return 0
def inspect(j):
    d=j["domain"];x=dict(p_domain=d,p_lease=j["lease"],p_state="retry",p_http=None,p_robots=None,p_feeds=[],p_policies=[],p_bytes=0,p_reason="transport",p_retry=0)
    try:
        u=safe(j["website_url"],d)
        p=base.url_parts(u)
        u=urllib.parse.urlunsplit(("https",p.hostname,p.path or "/","",""))
        rb,meta,body=base.fetch("https://"+p.hostname+"/robots.txt");x["p_robots"]=rb;x["p_retry"]=retry(meta)
        if rb==429 or rb>=500:x["p_reason"]="robots_temporary";return x
        if rb!=404 and (rb!=200 or not base.robots_rules(body.decode("utf-8",errors="replace"),u)):
            x.update(p_state="restricted",p_reason="robots_or_access");return x
        code,meta,body=base.fetch(u);x.update(p_http=code,p_retry=max(x["p_retry"],retry(meta)))
        if code==429 or code>=500:x["p_reason"]="temporary_http";return x
        if code!=200 or not re.search("text/html|application/xhtml\\+xml",meta.get("content-type",""),re.I):
            x.update(p_state="restricted",p_reason="access_redirect_or_non_html");return x
        if len(body)>1000000:x["p_reason"]="response_size";return x
        a=Links(u,d);a.feed(body.decode("utf-8",errors="replace"))
        x.update(p_state="feed_review" if a.feeds else "no_feed",p_feeds=sorted(a.feeds),p_policies=sorted(a.policies),p_bytes=len(body),p_reason="declared_feed_requires_rights_review" if a.feeds else "no_declared_feed_on_checked_page")
    except ValueError:x.update(p_state="invalid",p_reason="invalid_url_or_dns_or_size")
    except Exception:x["p_reason"]="transport"
    return x

def main():
    start=time.monotonic()
    jobs=call("claim")
    if jobs==[] and (os.environ.get("FX_NEWS_HOST_TOKEN") or os.environ.get("FX_NEWS_SCHEDULED")=="1"):
        print("No eligible work or host quota reached",flush=True);return
    if not isinstance(jobs,list) or not 1<=len(jobs)<=250:raise SystemExit("No eligible queue lease")
    print("CLAIMED",len(jobs),flush=True)
    counts=collections.Counter();http=0;feeds=0;policies=0;saved=0
    # One lease per domain, 8 concurrent workers, at most two GETs per domain.
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        pending=[pool.submit(inspect,j) for j in jobs]
        batch=[]
        for f in concurrent.futures.as_completed(pending):
            x=f.result();batch.append(x);counts[x["p_state"]]+=1;http+=int(x["p_http"] is not None or x["p_robots"] is not None);feeds+=len(x["p_feeds"]);policies+=len(x["p_policies"])
            if len(batch)==20:
                result=call("finish",batch);saved+=int(result["saved"]);batch=[]
                print("SAVED",saved,"HTTP",http,"FEED_LINKS",feeds,flush=True)
        if batch:saved+=int(call("finish",batch)["saved"])
    print("BULK_PROBE",json.dumps(dict(claimed=len(jobs),saved=saved,http_responses=http,feed_links=feeds,policy_links=policies,states=dict(counts),seconds=round(time.monotonic()-start,1))),flush=True)
    assert saved==len(jobs) and http>0,"Secure live transport not accepted"
if __name__=="__main__":main()
