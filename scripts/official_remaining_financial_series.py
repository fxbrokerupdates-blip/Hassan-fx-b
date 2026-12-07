"""Retrieve independent official source series for read-only reconciliation."""
import urllib.request,urllib.parse,json,csv,io,sys
from decimal import Decimal
def fetch(url,accept):
 req=urllib.request.Request(url,headers={"Accept":accept,"User-Agent":"FX Broker Updates public statistical reconciliation"})
 with urllib.request.urlopen(req,timeout=45) as response:
  assert urllib.parse.urlsplit(response.url).scheme=="https"
  raw=response.read(25_000_001);assert len(raw)<=25_000_000
  return raw
kind=sys.argv[1]
if kind=="world":
 areas={"AUS":"AU","CAN":"CA","CHE":"CH","GBR":"GB","JPN":"JP","NZL":"NZ","USA":"US","EMU":"XM"}
 for code,indicator in [("FP.CPI.TOTL.ZG","inflation"),("NY.GDP.MKTP.KD.ZG","gdp_growth"),("SL.UEM.TOTL.ZS","unemployment")]:
  url="https://api.worldbank.org/v2/country/"+";".join(areas)+"/indicator/"+code+"?date=2020:2025&format=json&per_page=100"
  data=json.loads(fetch(url,"application/json"),parse_float=Decimal)
  assert isinstance(data,list) and len(data)==2 and data[0]["pages"]==1
  for x in data[1]:
   assert x["indicator"]["id"]==code and x["countryiso3code"] in areas
   if x["value"] is not None:print("SOURCE_ROW",json.dumps(["World Bank",areas[x["countryiso3code"]],indicator,x["date"]+"-01-01",str(x["value"])]),flush=True)
elif kind=="ecb":
 url="https://data-api.ecb.europa.eu/service/data/FM/B.U2.EUR.4F.KR.DFR.LEV?startPeriod=2025-10-22&endPeriod=2026-12-06&format=csvdata"
 for x in csv.DictReader(io.StringIO(fetch(url,"text/csv").decode("utf-8-sig"))):
  if x.get("OBS_VALUE"):print("SOURCE_ROW",json.dumps(["ECB","XM","deposit_rate",x["TIME_PERIOD"],x["OBS_VALUE"]]),flush=True)
elif kind=="bis":
 url="https://stats.bis.org/api/v1/data/BIS,WS_CBPOL,1.0/D.AU+CA+CH+GB+JP+NZ+US+XM?startPeriod=2025-04-17&endPeriod=2026-12-01&format=csv"
 raw=fetch(url,"text/csv")
 reader=csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))
 print("BIS_COLUMNS",reader.fieldnames,flush=True)
 for x in reader:
  area=x.get("REF_AREA","").split(":")[0].strip()
  if area in ("AU","CA","CH","GB","JP","NZ","US","XM") and x.get("OBS_VALUE"):print("SOURCE_ROW",json.dumps(["BIS",area,"policy_rate",x["TIME_PERIOD"],x["OBS_VALUE"]]),flush=True)
elif kind=="cot":
 # CFTC TFF futures-only official public reporting dataset; exact contract codes.
 codes={"090741":"CAD","092741":"CHF","096742":"GBP","097741":"JPY","099741":"EUR","232741":"AUD","112741":"NZD"}
 fields=["cftc_contract_market_code","report_date_as_yyyy_mm_dd","open_interest_all","asset_mgr_positions_long","asset_mgr_positions_short","lev_money_positions_long","lev_money_positions_short"]
 q={"$select":",".join(fields),"$where":"report_date_as_yyyy_mm_dd between '2025-11-25T00:00:00' and '2026-12-01T23:59:59' AND cftc_contract_market_code in ("+",".join("'"+x+"'" for x in codes)+")","$limit":"2000"}
 url="https://publicreporting.cftc.gov/resource/gpe5-46if.json?"+urllib.parse.urlencode(q)
 rows=json.loads(fetch(url,"application/json"))
 assert isinstance(rows,list)
 for x in rows:
  print("SOURCE_ROW",json.dumps([codes[x[fields[0]]],x[fields[1]][:10],*[x[f] for f in fields[2:]]]),flush=True)
else:raise ValueError(kind)
