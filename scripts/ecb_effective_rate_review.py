import urllib.request,json,csv,io,datetime
url="https://data-api.ecb.europa.eu/service/data/FM/D.U2.EUR.4F.KR.DFR.LEV?startPeriod=2024-01-01&endPeriod=2026-12-06&format=csvdata"
with urllib.request.urlopen(urllib.request.Request(url,headers={"Accept":"text/csv","User-Agent":"FX Broker Updates public statistical reconciliation"}),timeout=45) as r:
 data=r.read(2000000)
changes=[]
for x in csv.DictReader(io.StringIO(data.decode("utf-8-sig"))):
 if x.get("OBS_VALUE"):
  assert x["FREQ"]=="D" and x["REF_AREA"]=="U2"
  changes.append([x["TIME_PERIOD"],x["OBS_VALUE"]])
assert changes
print("ECB_CHANGES",json.dumps(sorted(changes)),flush=True)
