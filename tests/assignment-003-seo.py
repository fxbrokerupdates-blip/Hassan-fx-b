import json,pathlib,re,xml.etree.ElementTree as E
from html.parser import HTMLParser
from urllib.parse import urlsplit
root=pathlib.Path.cwd();m=json.loads((root/'seo/public-pages.json').read_text());articles=json.loads((root/'seo/news-public-articles.json').read_text());origin=m['origin']
routes={p['route'] for p in m['pages']}|{'/brokers/'+p['slug'] for p in m['profiles']}|{'/news/'+a['slug'] for a in articles}
class Page(HTMLParser):
 def __init__(self):super().__init__();self.meta={};self.canon=[];self.links=[]
 def handle_starttag(self,tag,attrs):
  a=dict(attrs)
  if tag=='meta':self.meta[a.get('property',a.get('name'))]=a.get('content')
  if tag=='link' and a.get('rel')=='canonical':self.canon.append(a.get('href'))
  if tag=='a':self.links.append(a.get('href',''))
def file(route):return root/(route.strip('/')+'/index.html' if route!='/' else 'index.html')
for route in sorted(routes):
 p=Page();p.feed(file(route).read_text());canonical=origin+('/' if route=='/' else route+'/')
 assert p.canon==[canonical],route
 assert p.meta['og:url']==canonical and all(p.meta.get(k) for k in ['description','og:title','og:description','og:image']),route
 for href in p.links:
  if not href.startswith('/') or href.startswith('//'):continue
  path=urlsplit(href).path
  if path=='/pages/':continue
  assert file(path.rstrip('/') or '/').exists(),(route,href)
ns={'s':'http://www.sitemaps.org/schemas/sitemap/0.9'}
a=[x.text for f in ['sitemap.xml','news-articles-sitemap.xml'] for x in E.parse(root/f).findall('.//s:loc',ns)]
assert len(a)==len(set(a))==len(routes)
assert set(a)=={origin+('/' if r=='/' else r+'/') for r in routes}
assert len(m['profiles'])==30
print('PASS',len(routes),'canonical static entries, OG metadata, sitemap uniqueness and static internal targets')
