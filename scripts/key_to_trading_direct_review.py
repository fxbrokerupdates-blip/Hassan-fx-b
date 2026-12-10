"""Bounded direct review for one profile. No database writes or automatic approvals."""
import re,json,hashlib,base64
from urllib.request import Request,build_opener,ProxyHandler
from urllib.parse import urlsplit
from regulator_direct_check import fetch,HOSTS
HOSTS.update({"keytotrading.com","www.keytotrading.com"})
root="https://keytotrading.com/"
pages=["accounts-overview/","forex/","deposit-methods/","withdrawal-methods/","contact/","legal-documents/","shares/","indices-trading/","commodities/"]
for p in pages:
 d,t=fetch(root+p+"?profile_review=20261205")
 # Bounded public excerpts only; no personal information.
 terms=["two types of accounts","the commission is","Standard account commission","minimum opening","30:1","20:1","10:1","5:1","Wire transfer Time","MasterCard Time","Visa Time","Skrill","Volumetrica","WebTerminal","MetaTrader 5","KLEIS EU LTD","not intended for residents","support@keytotrading.com","third party","same source","trading name of Kleis"]
 excerpts={}
 for term in terms:
  m=re.search(re.escape(term),t,re.I)
  if m:excerpts[term]=t[max(0,m.start()-40):m.start()+min(480,len(t)-m.start())]
 print(json.dumps({"page":p,"observation":d,"excerpts":excerpts},ensure_ascii=False),flush=True)
# Official logo referenced by the broker's forex page; accept only a bounded JPEG.
url=root+"wp-content/themes/ktm/images/logo-widget.jpg"
try:
 with build_opener(ProxyHandler({})).open(Request(url,headers={"User-Agent":"FXBrokerUpdates-ProfileReview/1.0"}),timeout=15) as resp:
  b=resp.read(22001)
  if urlsplit(resp.url).hostname not in HOSTS or resp.status!=200 or not b.startswith(b"\xff\xd8\xff") or len(b)>22000:raise ValueError("Unexpected logo")
  print(json.dumps({"logo":url,"sha256":hashlib.sha256(b).hexdigest(),"bytes":len(b),"base64":base64.b64encode(b).decode()}),flush=True)
except Exception as e: print(json.dumps({"logo":url,"error":type(e).__name__}),flush=True)

# Inspect the official FSPR search navigation; no inference from a registration landing page.
HOSTS.update({"fsp-register.companiesoffice.govt.nz"})
d,t=fetch("https://fsp-register.companiesoffice.govt.nz/help-centre/getting-started-on-the-register/searching/")
print(json.dumps({"alternativeFSPR":d,"exactLicenceFound":bool(re.search(r"FSP403326",t))}),flush=True)
