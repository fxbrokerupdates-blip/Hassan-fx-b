"""Live SEC metadata -> isolated scheduler, duplicate protection and reviewed public rendering."""
import os,subprocess,json
from urllib.request import Request,urlopen
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
sql("insert into brokers(slug,name,status,is_sample) values('interactive-brokers','Interactive Brokers','active',false) on conflict(slug) do nothing")
bid=sql("select id from brokers where slug='interactive-brokers' and lower(trim(name))='interactive brokers' and status='active' and not is_sample")
assert bid
sql("update news_sources set enabled=false;update scheduled_jobs set enabled=false")
# The isolated migrations may already seed this source. feed_url has no unique
# constraint, so ON CONFLICT(feed_url) cannot be used. Reuse exactly one
# existing row or insert it when absent; refuse ambiguous duplicate fixtures.
feed_url="https://data.sec.gov/submissions/CIK0001381197.json"
assert int(sql(f"select count(*) from news_sources where feed_url='{feed_url}'"))<=1, "Ambiguous SEC source fixture"
sid=sql(f"""with existing as (
 update news_sources set broker_id='{bid}',enabled=true,trusted=true,auto_publish=false,collection_permitted=true,next_run_at=now()-interval '1 second'
 where feed_url='{feed_url}' returning id
), inserted as (
 insert into news_sources(name,website_url,feed_url,source_type,news_type,broker_id,refresh_minutes,enabled,trusted,auto_publish,collection_permitted,next_run_at)
 select 'SEC EDGAR Interactive Brokers Group','https://www.sec.gov/edgar/browse/?CIK=1381197','{feed_url}','institution','broker','{bid}',60,true,true,false,true,now()-interval '1 second'
 where not exists(select 1 from existing) returning id
)
select id from existing union all select id from inserted""")
assert len(sid.splitlines())==1 and sid, "Expected exactly one SEC source fixture"
def tick():
 sql(f"update news_sources set next_run_at=now()-interval '1 second',locked_until=null where id='{sid}';update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='news_refresh'")
 req=Request("http://localhost:3100/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
 with urlopen(req,timeout=60) as res:job=next(x for x in json.load(res)["ran"] if x["key"]=="news_refresh")
 assert job["ok"],sql(f"select coalesce(last_error,'no source error') from news_sources where id='{sid}'")
tick()
n=int(sql(f"select count(*) from news_articles where source_id='{sid}'"))
assert n>0,"No eligible recent official SEC filing"
assert sql(f"select count(*) from news_articles where source_id='{sid}' and (broker_id is distinct from '{bid}'::uuid or status<>'pending_review' or original_published_at is null or original_url not like 'https://sec.gov/Archives/edgar/data/1381197/%' or content_origin<>'source_excerpt')")=="0"
tick()
assert int(sql(f"select count(*) from news_articles where source_id='{sid}'"))==n
print("PASS actual SEC issuer ingestion, broker mapping, publication review, scheduling and deduplication",n,flush=True)
# Only the independently reviewed filing index may be published in the disposable local stack.
row=sql(f"select id||'|'||slug from news_articles where source_id='{sid}' and original_url like '%0001381197-26-000163-index.htm'")
assert row,"Independently reviewed filing not returned by feed"
aid,slug=row.split("|")
with sync_playwright() as p:
 browser=p.chromium.launch()
 admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"])
 page=admin.new_page();page.goto("http://localhost:3100/admin/r/news/"+aid)
 page.locator("#f-status").select_option("published")
 reason=page.locator("#f-needs_review_reason")
 if reason.count():reason.fill("")
 page.get_by_role("button",name="Save",exact=True).click()
 expect(page.get_by_text("Saved",exact=False).first).to_be_visible(timeout=15000)
 assert sql(f"select status from news_articles where id='{aid}'")=="published"
 visitor=browser.new_page()
 res=visitor.goto("http://localhost:3100/news/"+slug)
 assert res.status==200
 expect(visitor.get_by_role("heading",name="Interactive Brokers Group, Inc. filed Form 10-Q (0001381197-26-000163)")).to_be_visible()
 expect(visitor.locator('a[href*="0001381197-26-000163-index.htm"]').first).to_be_visible()
 browser.close()
print("PASS reviewed official filing rendered publicly in isolated browser",flush=True)
