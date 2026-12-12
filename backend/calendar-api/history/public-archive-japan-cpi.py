"""Append authorized Japan national CPI release vintages to public fallback only."""
import argparse, datetime as dt, io, json, re, unicodedata, urllib.request
from pathlib import Path
from zoneinfo import ZoneInfo
from pypdf import PdfReader

BASE='https://www.stat.go.jp'
PROVIDER='Statistics Bureau of Japan'
METRICS={
 'jp-cpi-yoy':('総合指数','Japan CPI, all items, year on year'),
 'jp-cpi-ex-fresh-yoy':('生鮮食品を除く総合指数','Japan CPI excluding fresh food, year on year'),
 'jp-cpi-ex-fresh-energy-yoy':('生鮮食品及びエネルギーを除く総合指数','Japan CPI excluding fresh food and energy, year on year'),
}
JST=ZoneInfo('Asia/Tokyo')
def request(path,limit):
    if not re.fullmatch(r'/info/mail/(?:back\.html|pdf/\d{8}_no\d+\.pdf)',path):
        raise ValueError('unauthorized path')
    with urllib.request.urlopen(BASE+path,timeout=12) as r:
        if r.geturl()!=BASE+path: raise ValueError('unexpected redirect')
        raw=r.read(limit+1)
    if len(raw)>limit: raise ValueError('oversized publication')
    return raw
def parse(raw):
    if not raw.startswith(b'%PDF'): raise ValueError('not PDF')
    reader=PdfReader(io.BytesIO(raw))
    if len(reader.pages)>30: raise ValueError('oversized document')
    txt=unicodedata.normalize('NFKC','\n'.join(p.extract_text(extraction_mode='layout') or '' for p in reader.pages))
    txt=re.sub(r'[ \t\u3000]+','',txt)
    head=re.findall(r'消費者物価指数\(全国:(\d{4})年(\d{1,2})月分\)',txt)
    if not head:return None
    if len(head)!=1:raise ValueError('ambiguous national CPI header')
    y,m=map(int,head[0]);period=dt.date(y,m,1).strftime('%Y-%m')
    values={}
    for key,(label,_) in METRICS.items():
        matches=re.findall(r'○'+label+r'は[0-9.]+と、1年前に比べ([0-9]+(?:\.[0-9]+)?)%の(上昇|下落)',txt)
        if len(matches)!=1:raise ValueError('unrecognized or ambiguous national CPI measure: '+key)
        num,direction=matches[0]; values[key]=('-' if direction=='下落' and float(num)!=0 else '')+num+'%'
    return period,values
def previous_period(p):
    d=dt.date.fromisoformat(p+'-01')-dt.timedelta(days=1)
    return d.strftime('%Y-%m')
def identity(r):
    return (r['provider'],r['currency'],r['series_key'],r['reference_period'],r['release_stage'],dt.datetime.fromisoformat(r['released_at'].replace('Z','+00:00')),r['value_kind'],r['metric'])
def append(archive,period,values,path,now):
    release_day=dt.datetime.strptime(path.split('/')[-1][:8],'%Y%m%d').date()
    if previous_period(release_day.strftime('%Y-%m'))!=period:raise ValueError('publication month mismatch')
    stamp=dt.datetime.combine(release_day,dt.time(8,30),JST).astimezone(dt.timezone.utc)
    if stamp>now:raise ValueError('future publication')
    existing={}
    for r in archive['rows']:
        existing.setdefault(identity(r),set()).add(r['value_text'])
    def add(row):
        i=identity(row)
        if i in existing:
            if existing[i]!={row['value_text']}:raise ValueError('conflicting Japan CPI vintage')
            return 0
        archive['rows'].append(row);existing[i]={row['value_text']};return 1
    n=0
    for k,v in values.items():
        common=dict(provider=PROVIDER,currency='JPY',series_key=k,reference_period=period,release_stage='initial',released_at=stamp.isoformat().replace('+00:00','Z'),metric=METRICS[k][1])
        n+=add(dict(common,value_kind='actual',value_text=v,source_url=BASE+path))
        prior=[r for r in archive['rows'] if r['provider']==PROVIDER and r['series_key']==k and r['reference_period']==previous_period(period) and r['value_kind']=='actual' and r['release_stage']=='initial']
        if len(prior)==1:
            n+=add(dict(common,value_kind='previous',value_text=prior[0]['value_text'],source_url=prior[0]['source_url']))
    return n
def main():
    ap=argparse.ArgumentParser();ap.add_argument('archive',type=Path);ap.add_argument('--verify',action='store_true');args=ap.parse_args()
    now=dt.datetime.now(dt.timezone.utc);local=now.astimezone(JST)
    archive=json.loads(args.archive.read_text())
    assert archive['schema']==1 and archive['mode']=='dated-official-archive-snapshot' and 275<=len(archive['rows'])<=25000
    target=previous_period(local.strftime('%Y-%m'))
    if not args.verify:
        if local.day<15 or not 8<=local.hour<=12:
            print('Japan CPI collection outside publication window');return
        if all(any(r['provider']==PROVIDER and r['series_key']==k and r['reference_period']==target and r['value_kind']=='actual' for r in archive['rows']) for k in METRICS):
            print('Japan CPI current reference period already present');return
    index=request('/info/mail/back.html',2000000).decode('shift_jis',errors='replace')
    paths=sorted(set(re.findall(r'href="(/info/mail/pdf/\d{8}_no\d+\.pdf)"',index)))
    if args.verify:
        candidates=['/info/mail/pdf/20261023_no1910.pdf','/info/mail/pdf/20261120_no1917.pdf']
        expected=[('2026-09',['2.1%','2.1%','2.4%']),('2026-10',['2.3%','2.2%','2.2%'])]
    else:
        candidates=[p for p in paths if p.split('/')[-1].startswith(local.strftime('%Y%m'))]
        if len(candidates)>20:raise ValueError('too many candidate publications')
    assert all(p in paths for p in candidates)
    added=0
    for i,p in enumerate(candidates):
        result=parse(request(p,1000000))
        if result is None:
            if args.verify:raise ValueError('expected national CPI missing')
            continue
        period,values=result
        if args.verify:
            assert (period,list(values.values()))==expected[i]
        elif period!=target:continue
        added+=append(archive,period,values,p,now)
    if args.verify:
        assert added==0, f'known release replay changed archive: {added}'
        print('JP_CPI_LIVE_REPLAY 2 releases / 6 actuals / 0 new observations')
    elif added:
        archive['asOf']=now.date().isoformat()
        args.archive.write_text(json.dumps(archive,ensure_ascii=False,indent=2)+'\n')
        print('JP_CPI_ADDED',added)
    else:print('No new verified national CPI publication available')
if __name__=='__main__':main()
