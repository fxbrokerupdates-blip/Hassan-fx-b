"""Bulk directory discovery and permission-gated verification, with private durable state.

Directory rows are NOT active sources. Never infer permission from a directory, HTTP 200,
robots.txt or feed markup. Run with an operator-reviewed manifest for publisher requests.
The local SQLite database and any exported candidate data must remain outside the repo.
"""
import argparse, concurrent.futures, datetime as dt, email.utils, hashlib, json
import os, pathlib, re, sqlite3, subprocess, time, urllib.parse
import news_bulk_discovery as base

PAGE=250
CLASSES={"Q106651372":"publisher","Q192283":"publisher","Q22687":"institution","Q11032":"publisher","Q66344":"central_bank","Q11691":"exchange","Q319845":"institution","Q1123526":"institution","Q3591545":"institution"}
def utc(): return dt.datetime.now(dt.timezone.utc)
def domain(url): return base.url_parts(url).hostname.removeprefix("www.")
def candidate_url(value):
    if not isinstance(value,str): return None
    value=value.strip()
    if value.lower().startswith("http://"):value="https://"+value[7:]
    if "://" not in value:value="https://"+value
    try:
        p=base.url_parts(value)
        if p.query or any(x in value for x in ("\n","\r","\\","@"," ")):return None
        if domain(value) in {"facebook.com","twitter.com","x.com","linkedin.com","youtube.com","wikipedia.org","wikidata.org","instagram.com","google.com"}:return None
        return value
    except (ValueError,UnicodeError):return None

def fdic_url(offset):
    if offset not in range(0,1000,PAGE):raise ValueError("FDIC page outside approved batch range")
    return "https://api.fdic.gov/banks/institutions?"+urllib.parse.urlencode({"filters":"ACTIVE:1","fields":"NAME,CERT,WEBADDR,ASSET","sort_by":"ASSET","sort_order":"DESC","limit":PAGE,"offset":offset,"format":"json"})
def wikidata_url(qid,offset):
    if qid not in CLASSES or offset not in range(0,2000,PAGE):raise ValueError("Directory page not allowed")
    query=f'SELECT ?item (MIN(STR(?website)) AS ?site) (SAMPLE(?name) AS ?label) WHERE {{ ?item wdt:P31 wd:{qid}; wdt:P856 ?website; rdfs:label ?name. FILTER(LANG(?name)="en") FILTER(STRSTARTS(STR(?website),"https://")) FILTER NOT EXISTS {{?item wdt:P576 ?end}} }} GROUP BY ?item ORDER BY ?item LIMIT 250 OFFSET {offset}'
    return "https://query.wikidata.org/sparql?format=json&query="+urllib.parse.quote(query,safe="")
def rows_from(directory,category,payload):
    if directory=="fdic":
        data=payload["data"]
        if not isinstance(data,list) or len(data)>PAGE:raise ValueError("Invalid FDIC page")
        source=[(str(x["data"]["CERT"]),x["data"].get("NAME"),x["data"].get("WEBADDR"),"US") for x in data]
    else:
        data=payload["results"]["bindings"]
        if not isinstance(data,list) or len(data)>PAGE:raise ValueError("Invalid Wikidata page")
        source=[(x["item"]["value"].rsplit("/",1)[-1],x["label"]["value"],x["site"]["value"],None) for x in data]
    rows=[]
    for external,name,site,country in source:
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}",external):raise ValueError("Invalid directory identity")
        # Preserve raw returned row counts including rejected candidates for the database audit.
        rows.append(dict(external_id=external,organization=name if isinstance(name,str) else "",website_url=candidate_url(site),category=category,country=country))
    return rows

def retry_seconds(meta,failures):
    value=meta.get("retry-after","")
    try: delay=int(value)
    except ValueError:
        try: delay=int((email.utils.parsedate_to_datetime(value)-utc()).total_seconds())
        except (ValueError,TypeError,OverflowError):delay=0
    return max(60,delay,min(86400,60*2**min(failures,10)))

def db(path):
    if pathlib.Path(path).resolve().is_relative_to(pathlib.Path(__file__).resolve().parents[1]):raise ValueError("Private checkpoint must be outside checkout")
    c=sqlite3.connect(path);c.execute("pragma journal_mode=WAL")
    c.executescript("""create table if not exists batches(key text primary key, state text not null, failures integer not null default 0, retry_at real not null default 0, result text);
    create table if not exists checks(key text primary key, state text not null, failures integer not null default 0, retry_at real not null default 0, evidence text, checked_at text); create table if not exists host_cooldowns(host text primary key, retry_at real not null);""")
    return c
def save_batch(c,key,state,failures,retry_at,result):
    with c:c.execute("insert into batches values(?,?,?,?,?) on conflict(key) do update set state=excluded.state,failures=excluded.failures,retry_at=excluded.retry_at,result=excluded.result",(key,state,failures,retry_at,json.dumps(result)))
def import_db(key,directory,url,rows):
    # The connection is private and explicitly restricted to the existing isolated project.
    conn=os.environ.get("NEWS_DEV_DATABASE_URL","")
    p=urllib.parse.urlsplit(conn)
    if p.scheme not in ("postgres","postgresql") or not (p.hostname=="db.uunqgrxixpbahftmdigc.supabase.co" or (p.hostname or "").endswith(".pooler.supabase.com") and (p.username or "").endswith(".uunqgrxixpbahftmdigc")):raise ValueError("Isolated development DB connection required")
    def lit(v):return "'"+v.replace("'","''")+"'"
    query="select fx_news_evidence.import_directory_batch("+",".join(lit(x) for x in (key,directory,url,json.dumps(rows,ensure_ascii=True)))+"::jsonb);"
    # Never put credentials on argv or print stderr containing connection details.
    env=dict(os.environ,PGDATABASE=conn,PGSSLMODE="require")
    result=subprocess.run(["psql","-X","-A","-t","-v","ON_ERROR_STOP=1"],input=query,text=True,capture_output=True,env=env,timeout=30)
    if result.returncode:raise RuntimeError("Isolated database import failed")
    return json.loads(result.stdout.strip())

def process_directory(c,directory,qid,offset,run_date,commit=False):
    url=fdic_url(offset) if directory=="fdic" else wikidata_url(qid,offset)
    key=f"fdic-{run_date}-assets-{offset}" if directory=="fdic" else f"wikidata-{run_date}-{qid}-{offset}"
    old=c.execute("select state,failures,retry_at,result from batches where key=?",(key,)).fetchone()
    if old and (old[0]=="committed" or (old[0]=="staged" and not commit) or old[0]=="restricted" or old[2]>time.time()):return {"key":key,"state":old[0],"skipped":True}
    failures=old[1] if old else 0
    if old and old[0]=="staged":
        rows=json.loads(old[3])["rows"]
    else:
        try:status,meta,body=base.fetch(url,{"Accept":"application/json"})
        except (OSError,ValueError,TimeoutError):
            save_batch(c,key,"retry",failures+1,time.time()+retry_seconds({},failures+1),{"error":"transport"});return {"key":key,"state":"retry"}
        if status!=200:
            restricted=status in (401,403,404) or 300<=status<400
            save_batch(c,key,"restricted" if restricted else "retry",failures+1,time.time()+retry_seconds(meta,failures+1),{"http":status});return {"key":key,"state":"restricted" if restricted else "retry","http":status}
        try:
            if "json" not in meta.get("content-type","").lower():raise ValueError("Directory returned non-JSON")
            rows=rows_from(directory,"institution" if directory=="fdic" else CLASSES[qid],json.loads(body))
        except (ValueError,KeyError,TypeError):
            save_batch(c,key,"retry",failures+1,time.time()+retry_seconds(meta,failures+1),{"error":"invalid_directory_response"});return {"key":key,"state":"retry"}
        save_batch(c,key,"staged",0,0,{"rows":rows})
    if commit:
        result=import_db(key,directory,url,rows)
        save_batch(c,key,"committed",0,0,result)
        return {"key":key,"state":"committed","result":result}
    return {"key":key,"state":"staged","retrieved":len(rows),"valid_urls":sum(bool(r["website_url"]) for r in rows)}

def review_manifest(records):
    if not isinstance(records,list) or len(records)>1000:raise ValueError("Manifest limit 1000")
    out=[];seen=set()
    for r in records:
        if not isinstance(r,dict):raise ValueError("Invalid review record")
        if r.get("collection_approved") is not True or r.get("publication_approved") is not True or not r.get("rights") or not r.get("reviewed_at") or not r.get("reviewer"):
            continue
        for k in ("url","rights"):base.url_parts(r[k])
        if not isinstance(r.get("article_hosts"),list) or not r["article_hosts"]:raise ValueError("Missing reviewed article hosts")
        for h in r["article_hosts"]:base.url_parts("https://"+h)
        if r["url"] in seen:continue
        seen.add(r["url"]);out.append(r)
    return out

def verify_bulk(c,records,workers=4):
    records=review_manifest(records)
    groups={}
    # Host-level serialization even when many organizations share one government host.
    for r in records:groups.setdefault(base.url_parts(r["url"]).hostname,[]).append(r)
    due=[]
    for host,rs in groups.items():
        cooldown=c.execute("select retry_at from host_cooldowns where host=?",(host,)).fetchone()
        if cooldown and cooldown[0]>time.time():continue
        current=[]
        for r in rs:
            key=hashlib.sha256(r["url"].encode()).hexdigest()
            old=c.execute("select state,failures,retry_at from checks where key=?",(key,)).fetchone()
            if old and (old[0]=="restricted" or old[2]>time.time()):continue
            current.append((key,r,old[1] if old else 0))
        if current:due.append(current)
    def run(group):
        results=[]
        for key,r,failures in group:
            try:
                # Check robots and then perform a bounded feed GET, no redirects.
                robots_status,meta,robots=base.fetch("https://"+base.url_parts(r["url"]).hostname+"/robots.txt")
                allowed=robots_status==404 or (robots_status==200 and base.robots_rules(robots.decode("utf-8",errors="replace"),r["url"]))
                if not allowed:
                    result={"status":"retry" if robots_status==429 or robots_status>=500 else "restricted","reason":"robots","http":robots_status}
                else:
                    status,meta,body=base.fetch(r["url"])
                    if status!=200:result={"status":"restricted" if status in (401,403,404) or 300<=status<400 else "retry","http":status}
                    else:
                        ctype=meta.get("content-type","").lower()
                        if not any(x in ctype for x in ("xml","rss","atom","json")):raise ValueError("Non-feed content type")
                        items,duplicates=base.parse_feed(body,r["article_hosts"])
                        # No raw feed body or headlines are exported; review of item rights remains separate.
                        result={"status":"verified" if items else "no_current_items","valid_items":len(items),"duplicates":duplicates,"bytes":len(body),"etag":meta.get("etag"),"last_modified":meta.get("last-modified"),"latest":max((x["published"] for x in items),default=None)}
            except (ValueError,OSError,TimeoutError,base.ET.ParseError,base.http.client.HTTPException):
                result={"status":"retry","reason":"transport_or_parse"};meta={}
            results.append((key,base.url_parts(r["url"]).hostname,result,failures,retry_seconds(meta,failures+1)))
            if result["status"]=="retry" and result.get("http")==429:break
        return results
    aggregate={}
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(4,max(1,workers))) as pool:
        for group in pool.map(run,due):
            for key,host,result,failures,delay in group:
                if result.get("http")==429:
                    with c:c.execute("insert into host_cooldowns values(?,?) on conflict(host) do update set retry_at=max(host_cooldowns.retry_at,excluded.retry_at)",(host,time.time()+delay))
                state=result["status"];aggregate[state]=aggregate.get(state,0)+1
                with c:c.execute("insert into checks values(?,?,?,?,?,?) on conflict(key) do update set state=excluded.state,failures=excluded.failures,retry_at=excluded.retry_at,evidence=excluded.evidence,checked_at=excluded.checked_at",(key,state,0 if state=="verified" else failures+1,time.time()+(3600 if state=="verified" else delay),json.dumps(result),utc().isoformat()))
    return aggregate

def main():
    ap=argparse.ArgumentParser();ap.add_argument("--checkpoint",required=True,type=pathlib.Path);ap.add_argument("--directory",choices=["fdic","wikidata"]);ap.add_argument("--class-id",choices=list(CLASSES),default="Q106651372");ap.add_argument("--offset",type=int,default=0);ap.add_argument("--date",default=utc().strftime("%Y%m%d"));ap.add_argument("--commit",action="store_true");ap.add_argument("--manifest",type=pathlib.Path)
    a=ap.parse_args()
    if not re.fullmatch(r"\d{8}",a.date):raise ValueError("Invalid batch date")
    a.checkpoint.parent.mkdir(parents=True,exist_ok=True)
    # Private file permissions by default on Unix.
    os.umask(0o077)
    with db(a.checkpoint) as c:
        if a.directory:print(json.dumps(process_directory(c,a.directory,a.class_id,a.offset,a.date,a.commit)))
        elif a.manifest:print(json.dumps(verify_bulk(c,json.loads(a.manifest.read_text()))))
        else:ap.error("Choose a directory or reviewed manifest")
if __name__=="__main__":main()
