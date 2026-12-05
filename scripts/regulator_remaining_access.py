"""Direct official remaining group checks. No status writes; no access bypass."""
import csv,json,os,re,time
from urllib.parse import quote_plus
from regulator_direct_check import fetch,HOSTS
HOSTS.update({"register.fca.org.uk","www.fca.org.uk","www.asic.gov.au","asic.gov.au","connectonline.asic.gov.au","www.cftc.gov","basic.nfa.futures.org","www.finma.ch","finma.ch"})
with open("research/broker-regulation-inventory-2026-12-04.csv") as f:
 rows=list(csv.DictReader(f))
if os.environ.get("FX_REGULATOR_LIVE_CHECK")!="1":raise SystemExit("Explicit live review required")
for row in rows:
 reg,entity=row["regulator"].split(" — ",1)
 if reg not in {"FCA","ASIC","CFTC","FINMA"}:continue
 slug=row["slug"]; num=row["license_number"]; name=entity.split(" (January")[0].split(" (FCM)")[0].split(" (RFED)")[0].split(" (UK warning")[0]
 if reg=="FCA":
  url="https://register.fca.org.uk/s/search?q="+quote_plus(num or name)+"&type=Companies"
 elif reg=="ASIC":url="https://www.asic.gov.au/online-services/search-asic-registers/professional-registers-search/"
 elif reg=="CFTC":url="https://basic.nfa.futures.org/"
 else:url="https://www.finma.ch/en/finma-public/authorised-institutions-individuals-and-products/"
 meta,t=fetch(url)
 found=re.search(re.escape(name),t,re.I)
 ctx=t[max(0,found.start()-90):found.end()+220] if found else ""
 out=dict(slug=slug,regulator=reg,entity=name,licence=num or None,observation=meta,entityTextFound=bool(found),context=ctx,disposition="current authorization unavailable")
 if reg=="FCA":
  notice,body=fetch(row["verification_url"])
  m=re.search(re.escape(name),body,re.I)
  out["notice"]=notice
  out["noticeContext"]=body[max(0,m.start()-90):m.end()+240] if m else ""
 print(json.dumps(out,ensure_ascii=False),flush=True)
 time.sleep(.5)
