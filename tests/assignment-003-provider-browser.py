"""Probe existing public TradingView embed rendering, not exchange quote entitlement.
All application APIs are fixture-only. No authentication or order action.
"""
import json,os,pathlib
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
base='http://127.0.0.1:8766'
os.environ['QA_BASE']=base
fixture={}
exec(pathlib.Path('tests/e2e/static-premium-acceptance.py').read_text().split('with sync_playwright() as p:')[0],fixture)
def provider(u):
 h=urlsplit(u).hostname or ''
 return any(h==d or h.endswith('.'+d) for d in ('tradingview.com','tradingview-widget.com','tradingview-widget.net'))
def intercept(r):
 if provider(r.request.url):
  if r.request.method in ('GET','HEAD','OPTIONS'):return r.continue_()
  return r.abort()
 return fixture['intercept'](r)
with sync_playwright() as pw:
 b=pw.chromium.launch()
 for width in (390,1440):
  c=b.new_context(viewport={'width':width,'height':900},reduced_motion='reduce')
  c.route('**/*',intercept)
  for slug in ('eurusd','xauusd','btcusd','aapl'):
   p=c.new_page();docs=[];out={'width':width,'instrument':slug,'frame_attached':False,'provider_document_2xx':False,'chart_canvas_visible':False,'quote_status':'not verified'}
   p.on('response',lambda r:docs.append(r.status) if r.request.resource_type=='document' and provider(r.url) else None)
   try:
    p.goto(base+'/pages/#/markets/'+slug,wait_until='domcontentloaded',timeout=15000)
    loc=p.locator('#fx-market-chart iframe').first
    loc.wait_for(state='attached',timeout=12000);out['frame_attached']=True
    p.wait_for_timeout(3500)
    fr=loc.element_handle().content_frame()
    if fr:
     out['provider_document_2xx']=any(200<=n<300 for n in docs)
     try:
      out['chart_canvas_visible']=fr.locator('canvas').first.is_visible(timeout=2000) if fr.locator('canvas').count() else False
     except Exception:pass
   except Exception as e:out['blocker']=type(e).__name__
   print('PROVIDER_SMOKE '+json.dumps(out),flush=True)
   p.close()
  c.close()
 b.close()
