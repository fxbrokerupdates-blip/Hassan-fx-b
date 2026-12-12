"""Private policy evidence inspection. License markers are hints, never approvals."""
import collections, concurrent.futures, hashlib, json, os, re, time
import urllib.parse, urllib.request
from html.parser import HTMLParser
import news_bulk_discovery as base

BRIDGE="https://uunqgrxixpbahftmdigc.supabase.co/functions/v1/fx-news-rights-runner"
AUD="fx-news-rights-development"
def call(op, payload=None):
    url=os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"]+"&audience="+urllib.parse.quote(AUD,safe="")
    req=urllib.request.Request(url,headers={"Authorization":"Bearer "+os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
    with urllib.request.urlopen(req,timeout=20) as r: token=json.load(r)["value"]
    req=urllib.request.Request(BRIDGE,data=json.dumps({"op":op,"results":payload}).encode(),headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"},method="POST")
    with urllib.request.urlopen(req,timeout=45) as r:return json.load(r)

class Policy(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True);self.parts=[];self.skip=0;self.licenses=set()
    def handle_starttag(self,tag,attrs):
        if tag in ("script","style","noscript","template"):self.skip+=1
        if self.skip:return
        a=dict(attrs)
        if tag in ("a","link") and "license" in (a.get("rel") or "").lower().split():
            href=a.get("href") or ""
            m=re.fullmatch(r"https?://creativecommons\.org/(licenses/(by|by-sa|by-nd|by-nc|by-nc-sa|by-nc-nd)/([0-9.]+)/?|publicdomain/zero/1\.0/?)",href,re.I)
            if m:self.licenses.add(m.group(1).lower())
    def handle_endtag(self,tag):
        if tag in ("script","style","noscript","template") and self.skip:self.skip-=1
    def handle_data(self,data):
        if not self.skip:self.parts.append(data)

def markers(body,publisher):
    p=Policy();p.feed(body.decode("utf-8",errors="replace"));text=" ".join(" ".join(p.parts).lower().split())
    licenses=set(p.licenses)
    for m in re.finditer(r"\bcc[- ]by(?:[- ](?:nc[- ]nd|nc[- ]sa|nc|nd|sa))?(?: +[234]\.0)?\b",text):licenses.add(m.group().replace(" ","-"))
    if re.search(r"\bpublic domain\b",text):licenses.add("public-domain-mentioned")
    if re.search(r"\bopen government licen[cs]e\b",text):licenses.add("open-government-licence-mentioned")
    words=[w for w in re.findall(r"[a-z0-9]+",publisher.lower()) if len(w)>3]
    return dict(license_markers=sorted(licenses)[:12],commercial_marker=bool(re.search(r"commercial (?:use|purposes)|even commercially|commercial and non-commercial",text)),restriction_marker=bool(re.search(r"non[- ]commercial|personal use only|prior (?:written )?permission|not (?:be )?used for (?:commercial|profit)|prohibit(?:ed|s)?|no derivatives|all rights reserved|automated (?:access|means|collection)|scraping",text)),attribution_marker=bool(re.search(r"attribution|credit the source|acknowledge(?:ment)? (?:of )?the source|cite the source",text)),third_party_marker=bool(re.search(r"third[- ]party|third parties|copyright holder",text)),publisher_marker=bool(words and sum(w in text for w in words)>=min(2,len(words))),reason="policy_markers_require_scope_review",bytes=len(body))

def inspect(job):
    out={k:job[k] for k in ("domain","policy_url","lease")}
    out.update(state="retry",http_status=None,robots_status=None,sha256=None,evidence={"reason":"transport"})
    try:
        u=job["policy_url"];p=base.url_parts(u)
        if p.hostname.removeprefix("www.")!=job["domain"] or p.port is not None:raise ValueError("scope")
        code,_,robots=base.fetch("https://"+p.hostname+"/robots.txt");out["robots_status"]=code
        if code==429 or code>=500:return out
        if code!=404 and (code!=200 or not base.robots_rules(robots.decode("utf-8",errors="replace"),u)):
            out.update(state="access_restricted",evidence={"reason":"robots_or_access"});return out
        code,meta,body=base.fetch(u);out["http_status"]=code
        if code in (401,403,451):
            out.update(state="access_restricted",evidence={"reason":"http_access"});return out
        if code!=200:return out
        if not re.search(r"text/html|application/xhtml\+xml|text/plain",meta.get("content-type",""),re.I):
            out.update(evidence={"reason":"unsupported_policy_format"});return out
        out.update(state="review",sha256=hashlib.sha256(body).hexdigest(),evidence=markers(body,job["publisher"]))
    except (ValueError,Exception):
        pass
    return out

def main():
    started=time.monotonic();jobs=call("claim")
    if not isinstance(jobs,list) or len(jobs)>250:raise RuntimeError("invalid lease response")
    if not jobs:print("RIGHTS_PAGE_BATCH no eligible work",flush=True);return
    counts=collections.Counter();saved=skipped=0;batch=[]
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        for f in concurrent.futures.as_completed([pool.submit(inspect,j) for j in jobs]):
            x=f.result();counts[x["state"]]+=1;batch.append(x)
            if len(batch)==20:
                r=call("finish",batch);saved+=int(r["saved"]);skipped+=int(r["skipped"]);batch=[]
        if batch:
            r=call("finish",batch);saved+=int(r["saved"]);skipped+=int(r["skipped"])
    print("RIGHTS_PAGE_BATCH",json.dumps(dict(claimed=len(jobs),saved=saved,skipped=skipped,states=dict(counts),seconds=round(time.monotonic()-started,1))),flush=True)
    if saved!=len(jobs) or skipped:raise RuntimeError("Incomplete evidence persistence")
if __name__=="__main__":main()
