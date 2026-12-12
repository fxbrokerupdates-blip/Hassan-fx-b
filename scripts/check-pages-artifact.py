"""Reject implementation/secret leakage and incomplete Pages site artifacts."""
import json, pathlib, xml.etree.ElementTree as E
from html.parser import HTMLParser
root=pathlib.Path('_site')
assert root.is_dir()
for name in ('backend','src','supabase','tests','scripts','docs','research','seo','.github','.git','.env','.env.example','package.json','package-lock.json'):
    assert not (root/name).exists(), 'Private build input leaked: '+name
assert all(not p.is_symlink() for p in root.rglob('*'))
assert all(not p.name.startswith('.env') and p.suffix!='.map' for p in root.rglob('*') if p.is_file())
assert (root/'CNAME').read_text().strip() in ('forexbrokerupdates.com','www.forexbrokerupdates.com')
for name in ('index.html','pages/app.js','pages/member.js','pages/config.js','robots.txt','sitemap.xml','news-articles-sitemap.xml','news-sitemap.xml','economic-calendar/index.html','economic-data/index.html','central-banks/index.html','market-intelligence/index.html','news/index.html'):
    assert (root/name).is_file(), 'Missing public route/asset '+name
rows=json.loads(pathlib.Path('seo/news-public-articles.json').read_text())
origin='https://www.forexbrokerupdates.com'
for a in rows:
    p=root/'news'/a['slug']/'index.html'
    assert p.is_file()
    html=p.read_text()
    assert 'rel="canonical" href="'+origin+'/news/'+a['slug']+'/"' in html
    assert 'content="'+('noindex,follow' if a['noindex'] else 'index,follow')+'"' in html
    assert 'application/ld+json' in html
for f in ('sitemap.xml','news-articles-sitemap.xml','news-sitemap.xml'):
    E.parse(root/f)
ns={'s':'http://www.sitemaps.org/schemas/sitemap/0.9'}
actual={x.text for x in E.parse(root/'news-articles-sitemap.xml').findall('.//s:loc',ns)}
assert actual=={origin+'/news/'+a['slug']+'/' for a in rows if not a['noindex']}
assert len(list(root.rglob('index.html')))>=100
print('NATIVE_PAGES_ARTIFACT PASS',len(rows),'original articles',len(actual),'indexable')
