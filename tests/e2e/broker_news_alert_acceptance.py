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
def article(slug,status,sample=False,broker=None):
    # Use the exact editorial lifecycle, never change triggers or grants.
    broker=broker or bid
    article_id=sql(f"""insert into news_articles(news_type,slug,title,summary,broker_id,source_id,content_origin,original_url,original_published_at,status,is_sample)
values('broker','{slug}','{slug}','Synthetic isolated alert acceptance only','{broker}','{sid}','source_excerpt','https://example.invalid/{slug}',now()-interval '2 minutes','pending_review',{str(sample).lower()}) returning id""")
    assert article_id and sql(f"select status from news_articles where id='{article_id}'")=="pending_review"
    if status=="published":
        sql(f"""begin; set local role authenticated;
select set_config('request.jwt.claim.sub','{aid}',true);
select set_config('request.jwt.claim.role','authenticated',true);
select public.review_collected_article('{article_id}',jsonb_build_object('status','published'),true,true);
commit;""")
        assert sql(f"select count(*) from news_articles where id='{article_id}' and status='published' and published_at is not null")=="1"
        assert sql(f"select count(*) from fx_editorial_private.attestations a join news_articles n on n.id=a.article_id where n.id='{article_id}' and a.reviewer_id='{aid}' and a.decision='published' and a.accuracy_confirmed and a.rights_confirmed and a.version=fx_editorial_private.version(n)")=="1"
    return article_id
eligible=article("isolated-broker-alert-published","published")
pending=article("isolated-broker-alert-pending","pending_review")
sample=article("isolated-broker-alert-sample","published",True)
cancelled=article("isolated-broker-alert-cancelled","published")
retry=article("isolated-broker-alert-retry","published")
scheduled=article("isolated-broker-alert-scheduled","published")
editorial=article("isolated-broker-alert-editorial","published")
other=sql("insert into brokers(slug,name,is_sample) values ('isolated-broker-alert-other','Isolated unrelated broker',false) returning id")
mismatch=article("isolated-broker-alert-mismatch","published",broker=other)
blocked=subprocess.run(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",f"set role service_role; update news_articles set status='published' where id='{pending}'"],capture_output=True,text=True)
assert blocked.returncode!=0 and "Exact editorial version requires review" in blocked.stderr
assert sql(f"select status from news_articles where id='{pending}'")=="pending_review"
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
