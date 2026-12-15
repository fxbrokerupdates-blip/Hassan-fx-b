"""Read-only public source probes; do not log keys or private records."""
import json,re,urllib.request,urllib.error,xml.etree.ElementTree as E
from pathlib import Path
from datetime import datetime,timezone
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urlencode
config=Path('pages/config.js').read_text()
url=re.search(r"url:'([^']+)'",config).group(1);key=re.search(r'key:"([^"]+)"',config).group(1)
assert url=='https://jxmskfnhivbzcbeflzcs.supabase.co' and key.startswith('sb_publishable_')
def get(url,headers={}):
 with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'FX Broker Updates read-only acceptance',**headers}),timeout=18) as r:
  data=r.read(4000001);assert len(data)<=4000000;return r.status,data
def rest(table,params):
 status,data=get(url+'/rest/v1/'+table+'?'+urlencode(params),{'apikey':key,'Accept':'application/json'})
 assert status==200;return json.loads(data)
def probe(name,fn):
 try:
  result=fn();print('LIVE PASS',name,json.dumps(result),flush=True)
 except Exception as e:print('LIVE BLOCKED',name,type(e).__name__,str(e)[:120].replace(key,'[redacted]'),flush=True)
def reference():
 rows=rest('fx_reference_rates',{'select':'currency,period,units_per_eur','currency':'in.(USD,GBP,JPY,AUD,NZD,CAD,CHF)','order':'period.desc,currency.asc','limit':'455'})
 assert rows and all(float(r['units_per_eur'])>0 for r in rows)
 status,xml=get('https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist-90d.xml')
 assert status==200
 official={p.attrib['time']:{r.attrib['currency']:float(r.attrib['rate']) for r in p} for p in E.fromstring(xml).iter() if 'time' in p.attrib}
 overlap=[r for r in rows if r['period'] in official and r['currency'] in official[r['period']]]
 assert overlap
 mismatches=[r for r in overlap if abs(float(r['units_per_eur'])-official[r['period']][r['currency']])>1e-8]
 assert not mismatches, f'{len(mismatches)} mismatching observations among {len(overlap)}'
 return {'records':len(rows),'compared':len(overlap),'latest':max(r['period'] for r in rows),'matched':len(overlap)}
def table(name,fields,params):
 rows=rest(name,{'select':fields,'limit':'100',**params});assert isinstance(rows,list) and rows
 return {'records':len(rows),'latest':max((r.get('period') or '') for r in rows)}
def calendar():
 status,data=get('https://fx-broker-calendar-api.vercel.app/api/calendar/public');d=json.loads(data);assert status==200 and d['schema']==1 and isinstance(d['events'],list)
 return {'events':len(d['events']),'generatedAt':d.get('generatedAt'),'mode':d.get('mode')}
def provider(kind):
 status,data=get('https://s3.tradingview.com/external-embedding/embed-widget-'+kind+'.js');assert status==200 and len(data)>100
 return {'http':status,'script_bytes':len(data),'quote_status':'not independently verified'}
with ThreadPoolExecutor(max_workers=5) as ex:
 tasks=[('ECB reference vs official source',reference),('macro_latest',lambda:table('macro_latest','provider,area,indicator,period,value',{})),('cot_currency_positions',lambda:table('cot_currency_positions','currency,period,open_interest,asset_long,asset_short',{'order':'period.desc'})),('public calendar',calendar)]
 tasks += [(kind,lambda k=kind:provider(k)) for kind in ('ticker-tape','market-quotes','market-overview','advanced-chart','technical-analysis','events')]
 tasks += [('forex table module',lambda:{'http':get('https://widgets.tradingview-widget.com/w/en/tv-forex-table.js')[0]})]
 list(ex.map(lambda x:probe(*x),tasks))
