"""Real Chromium, isolated deterministic fixtures. No live feed or production performance claim."""
import os,json,pathlib,time,statistics,re
from urllib.parse import urlsplit,parse_qs
from datetime import datetime,timezone,timedelta
from playwright.sync_api import sync_playwright
ROOT=pathlib.Path.cwd()
BASE='http://127.0.0.1:8766'
OLD='http://127.0.0.1:8767'
os.environ['QA_BASE']=BASE
fixture={}
exec((ROOT/'tests/e2e/static-premium-acceptance.py').read_text().split('with sync_playwright() as p:')[0],fixture)
rates=[dict(currency=c,period=(datetime.now(timezone.utc).date()-timedelta(days=i+1)).isoformat(),units_per_eur=v*(1+i*.0002)) for i in range(75) for c,v in [('USD',1.1),('GBP',.85),('JPY',160),('AUD',1.65),('NZD',1.8),('CAD',1.45),('CHF',.95)]]
news=[dict(id='qa-article-1',slug='qa-article-1',title='QA published research',summary='Fixture only. Not a published market observation.',content='Fixture only',news_type='trading',market='forex',priority='normal',published_at='2026-12-01T00:00:00Z',source_name='Fixture',is_sample=False)]
def intercept(r,origin):
 u=urlsplit(r.request.url)
 if u.netloc==urlsplit(origin).netloc:
  return r.continue_()
 if r.request.method=='OPTIONS':return r.fulfill(status=204,headers={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'*','Access-Control-Allow-Methods':'GET,OPTIONS'})
 if '/rest/v1/' in u.path and r.request.method=='GET':
  table=u.path.rsplit('/',1)[-1];q=parse_qs(u.query)
  if table in ('fx_reference_rates','news_articles'):
   data=rates if table=='fx_reference_rates' else news
   if q.get('currency',[''])[0].startswith('eq.'):data=[x for x in data if x['currency']==q['currency'][0][3:]]
   if q.get('limit'):data=data[:int(q['limit'][0])]
   return r.fulfill(status=200,content_type='application/json',headers={'Access-Control-Allow-Origin':'*'},body=json.dumps(data))
 fixture['BASE']=origin
 return fixture['intercept'](r)
def go(p,origin,route,sel,clean=False):
 url=origin+(route if clean else '/pages/#'+route)
 p.goto(url,wait_until='domcontentloaded',timeout=20000);p.locator(sel).first.wait_for(timeout=15000,state='attached' if sel.endswith(' script') else 'visible')
 assert not p.locator('main h1').filter(has_text='Unable to open page').count(),route
def context(browser,origin,width):
 c=browser.new_context(viewport={'width':width,'height':900},reduced_motion='reduce')
 c.route('**/*',lambda r:intercept(r,origin));return c
paths=[('home','/','#v2-home-brokers .hp-broker-line'),('directory','/brokers','.bd-table tbody tr'),('profile','/brokers/qa-broker-01','.bp-hero'),('news','/news','.fxc-feature'),('calendar','/economic-calendar','#fx-calendar'),('intelligence','/market-intelligence','#fx-intel-result .fx-intel-bars'),('markets','/markets','#mv-chart script')]
metrics=[]
with sync_playwright() as pw:
 b=pw.chromium.launch()
 for width in (390,1440):
  # Alternate variants with fresh contexts; 3 samples per page/variant.
  for name,route,sel in paths:
   for origin,variant in [(OLD,'before'),(BASE,'after')]:
    samples=[]
    for _ in range(3):
     c=context(b,origin,width)
     c.add_init_script("""window.qaMetrics={cls:0,lcp:null};try{new PerformanceObserver(l=>{for(const e of l.getEntries())if(!e.hadRecentInput)window.qaMetrics.cls+=e.value}).observe({type:'layout-shift',buffered:true});new PerformanceObserver(l=>{for(const e of l.getEntries())window.qaMetrics.lcp=e.startTime}).observe({type:'largest-contentful-paint',buffered:true})}catch{}""")
     p=c.new_page();requests=[];p.on('request',lambda r:requests.append(r.url))
     start=time.perf_counter();go(p,origin,route,sel);ready=round((time.perf_counter()-start)*1000,2);p.wait_for_timeout(250)
     perf=p.evaluate("({cls:window.qaMetrics.cls,lcp:window.qaMetrics.lcp,js:performance.getEntriesByType('resource').filter(x=>x.name.includes('/pages/')&&/\\.js(\\?|$)/.test(x.name)).reduce((a,x)=>a+x.decodedBodySize,0),overflow:document.documentElement.scrollWidth>innerWidth+1})")
     samples.append(dict(ready_ms=ready,rest=sum('/rest/v1/' in x for x in requests),refs=sum('/rest/v1/fx_reference_rates?' in x for x in requests),provider=sum('external-embedding/embed-widget' in x for x in requests),**perf))
     c.close()
    d={'variant':variant,'width':width,'page':name}
    for k in ('ready_ms','rest','refs','provider','cls','js','lcp'):
     v=[x[k] for x in samples if x[k] is not None];d[k]=round(statistics.median(v),3) if v else None
    d['overflow_samples']=sum(x['overflow'] for x in samples);metrics.append(d)
    print('PERF '+json.dumps(d),flush=True)
  c=context(b,BASE,width);p=c.new_page();p.set_default_timeout(10000)
  go(p,BASE,'/trading-tools','.calc-card')
  slugs=p.evaluate("FXCalculators.list.map(x=>x[0])")
  assert len(slugs)==21
  for slug in slugs:
   go(p,BASE,'/trading-tools/'+slug,'#calc-output .calc-value')
   first=p.locator('#calc-form input').first
   first.fill('')
   assert 'Inputs changed' in p.locator('#calc-output').inner_text()
   p.locator('#calc-form button').click()
   assert 'Invalid input' in p.locator('#calc-output').inner_text()
   assert p.evaluate('document.documentElement.scrollWidth<=innerWidth+1'),slug
  print('PASS browser',width,'21 calculator forms and stale result rejection',flush=True)
  go(p,BASE,'/trading-sessions','#session-cards .calc-card')
  assert p.locator('#session-cards .calc-card').count()==4
  go(p,BASE,'/markets','#mv-chart script')
  assert p.evaluate('FXMarkets.allInstruments.length')==24
  registry=p.evaluate('FXMarkets.allInstruments')
  for slug,label,symbol in registry:
   go(p,BASE,'/markets/'+slug,'#fx-market-chart script')
   cfg=json.loads(p.locator('#fx-market-chart script').text_content());assert cfg['symbol']==symbol,(slug,cfg)
   assert p.locator('#fx-market-chart .tradingview-widget-copyright a').count()==1
   assert p.evaluate('document.documentElement.scrollWidth<=innerWidth+1'),slug
  print('PASS browser',width,'24 configured market instrument routes and provider attribution (not live price acceptance)',flush=True)
  go(p,BASE,'/markets/eurusd/','#fx-symbol',True)
  p.select_option('#fx-symbol','bnbusd')
  p.wait_for_url(BASE+'/markets/bnbusd/')
  assert p.locator('link[rel=canonical]').get_attribute('href')=='https://www.forexbrokerupdates.com/markets/bnbusd/'
  go(p,BASE,'/brokers/','.bd-table tbody tr',True)
  # Clean links and query navigation, no hash escape on canonical entry.
  assert p.evaluate("link('/brokers?rated=1')")=="/brokers/?rated=1"
  assert p.evaluate("link('/dashboard')")=="/pages/#/dashboard"
  assert p.evaluate("link('/news/official-0d243129797917448a461496d031b46a')")=="/news/official-0d243129797917448a461496d031b46a/"
  print('PASS browser',width,'clean public routes, published article URLs and legacy private boundary',flush=True)
  c.close()
 b.close()
pathlib.Path('/tmp/assignment003-perf.json').write_text(json.dumps(metrics,indent=2))
for width in (390,1440):
 for page in ('home','intelligence'):
  old=next(x for x in metrics if x['variant']=='before' and x['width']==width and x['page']==page)
  new=next(x for x in metrics if x['variant']=='after' and x['width']==width and x['page']==page)
  expected=(7,1) if page=='home' else (14,2)
  assert (old['refs'],new['refs'])==expected,(width,page,old,new)
print('PASS measured reference request reduction 7 to 1 on home, 14 to 2 on intelligence, both viewports',flush=True)
