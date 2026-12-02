"""End-of-job isolated broker-source scheduler acceptance; no external delivery."""
import json, os, subprocess
from urllib.request import Request, urlopen
from playwright.sync_api import sync_playwright, expect

BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
aid=sql("select id from profiles where email='desktop-admin@test.local'")
bid=sql("select id from brokers where slug='desktop-profile-fixture'")
assert uid and aid and bid
# Last test in this disposable CI database; it does not connect to provider services.
sid=sql(f"""insert into news_sources(name,feed_url,source_type,news_type,broker_id,enabled,trusted,collection_permitted,auto_publish)
values('Isolated broker alert source','https://example.invalid/broker-alert-test.xml','broker_press','broker','{bid}',true,true,true,true) returning id""")
assert sid
sql(f"""insert into favourite_brokers(user_id,broker_id,notify) values('{uid}','{bid}',true),('{aid}','{bid}',true)
on conflict(user_id,broker_id) do update set notify=true;
update notification_preferences set followed_broker=(user_id='{uid}') where user_id in ('{uid}','{aid}')""")
def article(slug,status,sample=False):
    return sql(f"""insert into news_articles(news_type,slug,title,summary,broker_id,source_id,content_origin,original_url,original_published_at,published_at,status,is_sample)
values('broker','{slug}','{slug}','Synthetic isolated alert acceptance only','{bid}','{sid}','source_excerpt','https://example.invalid/{slug}',now()-interval '2 minutes',now()-interval '1 minute','{status}',{str(sample).lower()}) returning id""")
eligible=article("isolated-broker-alert-published","published")
pending=article("isolated-broker-alert-pending","pending_review")
sample=article("isolated-broker-alert-sample","published",True)
cancelled=article("isolated-broker-alert-cancelled","published")
retry=article("isolated-broker-alert-retry","published")
scheduled=article("isolated-broker-alert-scheduled","published")
editorial=article("isolated-broker-alert-editorial","published")
other=sql("insert into brokers(slug,name,is_sample) values ('isolated-broker-alert-other','Isolated unrelated broker',false) returning id")
mismatch=article("isolated-broker-alert-mismatch","published")
sql(f"update news_articles set broker_id='{other}' where id='{mismatch}'")
sql(f"""insert into notifications(title,category,status,dedupe_key,audience)
values('Cancelled isolated broker notice','followed_broker','cancelled','article:{cancelled}',jsonb_build_object('type','broker_followers','broker_id','{bid}'))""")
sql(f"""insert into notifications(title,category,status,dedupe_key,audience,link)
values('Recovered isolated broker notice','followed_broker','draft','article:{retry}',jsonb_build_object('type','broker_followers','broker_id','{bid}'),'/news/isolated-broker-alert-retry');
insert into notifications(title,category,status,dedupe_key,audience,scheduled_at)
values('Future isolated broker notice','followed_broker','scheduled','article:{scheduled}',jsonb_build_object('type','broker_followers','broker_id','{bid}'),now()+interval '1 hour');
insert into notifications(title,category,status,dedupe_key,audience,link)
values('Editorial isolated draft','breaking_broker','draft','article:{editorial}',jsonb_build_object('type','all'),'/news/isolated-broker-alert-editorial')""")
sql("update scheduled_jobs set enabled=false where key<>'notifications_dispatch'")
def tick():
    sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='notifications_dispatch'")
    request=Request(BASE+"/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
    with urlopen(request,timeout=45) as response:result=json.load(response)
    job=next(x for x in result["ran"] if x["key"]=="notifications_dispatch")
    assert job["ok"] and not job.get("skipped"),job
    return job["details"]
assert tick()["broker_news_notices"]==2
nid=sql(f"select id from notifications where dedupe_key='article:{eligible}'")
assert nid
assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{uid}'")=="1"
assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{aid}'")=="0"
assert sql(f"select count(*) from notifications where dedupe_key in ('article:{pending}','article:{sample}','article:{mismatch}')")=="0"
assert sql(f"select status from notifications where dedupe_key='article:{cancelled}'")=="cancelled"
assert sql(f"select status from notifications where dedupe_key='article:{scheduled}'")=="scheduled"
assert sql(f"select count(*) from user_notifications u join notifications n on n.id=u.notification_id where n.dedupe_key='article:{retry}' and u.user_id='{uid}'")=="1"
assert sql(f"select status from notifications where dedupe_key='article:{editorial}'")=="draft"
assert tick()["broker_news_notices"]==0
assert sql(f"select count(*) from user_notifications where notification_id='{nid}'")=="1"
with sync_playwright() as p:
    browser=p.chromium.launch()
    page=browser.new_page(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
    page.goto(BASE+"/dashboard/notifications")
    notice=page.get_by_role("button",name="isolated-broker-alert-published",exact=True)
    expect(notice).to_be_visible()
    notice.click()
    expect(page).to_have_url(BASE+"/news/isolated-broker-alert-published")
    assert sql(f"select count(*) from user_notifications where notification_id='{nid}' and user_id='{uid}' and read_at is not null")=="1"
    browser.close()
print("PASS scheduled broker source notification, preference/opt-out, pending/sample exclusion, cancellation, shared dedupe, member navigation and persisted read state")
