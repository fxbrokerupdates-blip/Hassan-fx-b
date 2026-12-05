"""Read-only launch audit of the currently assigned public production domain.
No account access, form submission, tracking scripts, credential use, or DB mutations.
TLS validated by Python's default CA trust. Route observations are not a release approval.
"""
import ssl,http.client,json,datetime,re,hashlib,concurrent.futures
from urllib.parse import urlsplit
HOST="forexbrokerupdates.com"
ROUTES=["/","/brokers","/compare-brokers","/broker-regulation","/broker-warnings","/broker-promotions","/broker-updates","/trading-updates","/news","/economic-calendar","/market-quotes","/market-intelligence","/currency-strength","/market-sentiment","/central-banks","/macroeconomic-data","/free-tools","/trading-calculators","/ib-programs","/ib-directory","/community","/search?q=gold","/about","/contact","/legal","/advertise","/newsletter","/privacy","/terms","/disclaimer","/free-tools/banner-prompts","/free-tools/video-scripts","/login","/signup","/forgot-password","/reset-password","/verify-email","/robots.txt","/sitemap.xml","/news-sitemap.xml","/dashboard","/admin"]
def observe(path,host=HOST):
 c=http.client.HTTPSConnection(host,timeout=12,context=ssl.create_default_context())
 now=datetime.datetime.now(datetime.timezone.utc).isoformat()
 try:
  c.connect()
  cert=c.sock.getpeercert()
  c.request("GET",path,headers={"User-Agent":"FXBrokerUpdates-OwnerLaunchAudit/1.0","Accept":"text/html,application/xml,text/plain","Accept-Encoding":"identity","Cache-Control":"no-cache"})
  res=c.getresponse(); raw=res.read(1_500_001); size=len(raw); text=raw[:1_500_000].decode("utf-8","replace")
  location=res.getheader("Location")
  dest=urlsplit(location or "")
  redirect_host=dest.hostname
  if dest.netloc and dest.hostname not in (HOST,"www."+HOST):location="external redirect (not followed)"
  status=res.status
  expected=(status in (302,303,307,308) and bool(location) and "/login" in location) if path in ("/admin","/dashboard") else status==200
  return dict(path=path,host=host,status=status,expected=expected,location=location,redirectHost=redirect_host,observedAt=now,tlsExpiry=cert.get("notAfter"),contentType=res.getheader("Content-Type"),bytes=min(size,1_500_000),truncated=size>1_500_000,sha256=hashlib.sha256(raw).hexdigest(),googleVerificationTag=bool(re.search(r'name=["\x27]google-site-verification["\x27]',text,re.I)) if path=="/" else None,gaTagReference=bool(re.search(r'googletagmanager\.com/gtag/js|google-analytics\.com/g/collect',text,re.I)) if path=="/" else None)
 except Exception as e:
  return dict(path=path,host=host,observedAt=now,expected=False,error=type(e).__name__,detail=str(e)[:180])
 finally:c.close()
if __name__=="__main__":
 roots=[observe("/",host) for host in (HOST,"www."+HOST)]
 for root in roots:print(json.dumps({"rootProbe":root}),flush=True)
 serving=[x["host"] for x in roots if x.get("status")==200]
 if not serving:
  print(json.dumps(dict(routes=0,expected=0,tlsVerified=sum(bool(x.get("tlsExpiry")) for x in roots),mode="No project-verified hostname serves 200; no unrelated redirects followed")),flush=True)
  raise SystemExit(0)
 with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
  rows=list(pool.map(lambda path:observe(path,serving[0]),ROUTES))
 for row in rows:print(json.dumps(row),flush=True)
 print(json.dumps(dict(routes=len(rows),expected=sum(x["expected"] for x in rows),tlsVerified=sum(bool(x.get("tlsExpiry")) for x in rows),mode="read-only observations; no assertion of launch readiness")),flush=True)
