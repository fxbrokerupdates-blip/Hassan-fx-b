"""Read-only full ECB reference-rate source retrieval, no credentials or DB writes."""
import csv,io,json,urllib.request,urllib.parse,datetime
from decimal import Decimal
currencies={"AUD","CAD","CHF","GBP","JPY","NZD","USD"}
url="https://data-api.ecb.europa.eu/service/data/EXR/D."+"+".join(sorted(currencies))+".EUR.SP00.A?startPeriod=2026-07-08&endPeriod=2026-12-04&format=csvdata"
req=urllib.request.Request(url,headers={"Accept":"text/csv","User-Agent":"FX Broker Updates public data reconciliation"})
with urllib.request.urlopen(req,timeout=35) as response:
 assert urllib.parse.urlsplit(response.url).hostname=="data-api.ecb.europa.eu"
 data=response.read(5_000_001)
 assert len(data)<=5_000_000
rows=list(csv.DictReader(io.StringIO(data.decode("utf-8-sig"))))
assert rows and {"CURRENCY","CURRENCY_DENOM","FREQ","EXR_TYPE","EXR_SUFFIX","TIME_PERIOD","OBS_VALUE"}.issubset(rows[0])
seen=set()
for x in rows:
 c=x["CURRENCY"];d=x["TIME_PERIOD"];v=x["OBS_VALUE"]
 assert c in currencies and x["CURRENCY_DENOM"]=="EUR" and x["FREQ"]=="D" and x["EXR_TYPE"]=="SP00" and x["EXR_SUFFIX"]=="A"
 assert datetime.date(2026,7,8)<=datetime.date.fromisoformat(d)<=datetime.date(2026,12,4)
 if not v:continue
 assert Decimal(v).is_finite() and Decimal(v)>0 and (c,d) not in seen
 seen.add((c,d))
 print("ECB_ROW",json.dumps([c,d,v],separators=(",",":")),flush=True)
assert {c for c,d in seen}==currencies
print("ECB_SOURCE_COMPLETE",len(seen),flush=True)
