"""Dedicated real application browser acceptance; isolated stack only."""
import os, subprocess
from datetime import datetime, timezone, timedelta
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
 return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],text=True).strip()
base="http://localhost:3100"
sid=sql("""insert into news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,auto_publish) values('Editorial acceptance source','https://www.federalreserve.gov/feeds/press_monetary.xml','central_bank','trading',false,true,false) returning id""").splitlines()[0]
aid=sql("""insert into news_articles(news_type,slug,title,summary,content_origin,source_id,source_name,original_url,original_published_at,status,is_sample) values('trading','editorial-acceptance-fixture','Editorial acceptance fixture','Original fixture summary','source_excerpt','%s','Editorial acceptance source','https://www.federalreserve.gov/fixture/editorial-test',now()-interval '1 day','pending_review',false) returning id"""%sid).splitlines()[0]
with sync_playwright() as p:
 browser=p.chromium.launch()
 admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900}).new_page()
 member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"]).new_page()
 guest=browser.new_page()
 editor=base+"/admin/r/news/"+aid
 for denied in [member,guest]:
  denied.goto(editor)
  expect(denied.locator("[data-editorial-review]")).to_have_count(0)
 guest.goto(base+"/news/editorial-acceptance-fixture")
 expect(guest.get_by_role("heading",name="Editorial acceptance fixture",exact=True)).to_have_count(0)
 admin.goto(base+"/admin/r/news?status=pending_review&q=Editorial+acceptance+fixture")
 admin.locator('input[data-row][value="'+aid+'"]').check()
 admin.once("dialog",lambda d:d.accept())
 admin.get_by_role("button",name="Set Published",exact=True).click()
 expect(admin.get_by_role("status").filter(has_text="individual source review")).to_be_visible()
 assert sql("select status from news_articles where id='%s'"%aid)=="pending_review"
 def load():
  admin.goto(editor)
  expect(admin.locator("[data-editorial-review]")).to_be_visible()
 def save():
  admin.get_by_role("button",name="Save",exact=True).click()
 def confirm():
  admin.locator('input[name="_source_accuracy_confirmed"]').check()
  admin.locator('input[name="_source_rights_confirmed"]').check()
 load()
 expect(admin.get_by_role("link",name="Open original source")).to_have_attribute("href","https://www.federalreserve.gov/fixture/editorial-test")
 expect(admin.locator("[data-editorial-review]")).to_contain_text("Original publication:")
 admin.locator("#f-status").select_option("published")
 admin.locator('input[name="_source_accuracy_confirmed"]').check()
 save()
 expect(admin.get_by_role("alert").filter(has_text="Confirm individual source")).to_be_visible()
 load();admin.locator("#f-status").select_option("published")
 admin.locator('input[name="_source_rights_confirmed"]').check();save()
 expect(admin.get_by_role("alert").filter(has_text="Confirm individual source")).to_be_visible()
 load();admin.locator("#f-status").select_option("published");confirm()
 admin.locator("#f-summary").fill("");admin.locator("#f-content").fill("");save()
 expect(admin.get_by_role("alert").filter(has_text="Add an original editorial")).to_be_visible()
 load();admin.locator("#f-status").select_option("rejected");admin.locator("#f-needs_review_reason").fill("");save()
 expect(admin.get_by_role("alert").filter(has_text="Record a rejection reason")).to_be_visible()
 load();admin.locator("#f-status").select_option("rejected");admin.locator("#f-needs_review_reason").fill("Fixture rejection reason");save()
 expect(admin.get_by_role("status").filter(has_text="Saved.")).to_be_visible()
 assert sql("select status||':'||needs_review_reason from news_articles where id='%s'"%aid)=="rejected:Fixture rejection reason"
 load();admin.locator("#f-status").select_option("published");confirm();save()
 expect(admin.get_by_role("status").filter(has_text="Saved.")).to_be_visible()
 assert sql("select status from news_articles where id='%s' and published_at is not null"%aid)=="published"
 guest.goto(base+"/news/editorial-acceptance-fixture")
 expect(guest.get_by_role("heading",name="Editorial acceptance fixture",exact=True)).to_be_visible()
 assert sql("select count(*) from fx_editorial_private.attestations where article_id='%s' and decision='published' and accuracy_confirmed and rights_confirmed"%aid)=="1"
 assert sql("select count(*) from fx_editorial_private.attestations where article_id='%s' and decision='rejected' and rejection_reason='Fixture rejection reason'"%aid)=="1"
 assert sql("select count(*) from fx_editorial_private.attestations a join news_articles n on n.id=a.article_id where a.article_id='%s' and a.decision='published' and a.version=fx_editorial_private.version(n)"%aid)=="1"
 # Try the actual database boundary as a trusted worker; even service_role cannot bypass review.
 def denied(q):
  proc=subprocess.run(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],capture_output=True,text=True)
  assert proc.returncode!=0,(q,proc.stdout)
 denied("set role service_role; update public.news_articles set summary='Unreviewed worker edit' where id='%s'"%aid)
 denied("set role service_role; update public.news_articles set source_id=null where id='%s'"%aid)
 denied("set role service_role; select * from fx_editorial_private.attestations")
 denied("set role anon; select public.review_collected_article('%s','{}',true,true)"%aid)
 assert sql("select summary from news_articles where id='%s'"%aid)=="Original fixture summary"
 # Exercise the real scheduled publication function with the actual isolated roles.
 # All fixture articles and source permission changes are confined to this disposable stack.
 member_id=sql("select id from auth.users where email='desktop-member@test.local'")
 reviewer_id=sql("select id from auth.users where email='desktop-admin@test.local'")
 assert len(member_id)==36 and len(reviewer_id)==36
 def as_user(user_id,q):
  return "begin; set local role authenticated; select set_config('request.jwt.claim.sub','"+user_id+"',true); select set_config('request.jwt.claim.role','authenticated',true); "+q+"; commit;"
 schedule_id=sql("""insert into news_articles(news_type,slug,title,summary,content_origin,source_id,source_name,original_url,original_published_at,status,is_sample) values('trading','editorial-schedule-fixture','Editorial schedule fixture','Reviewed scheduled text','source_excerpt','%s','Editorial acceptance source','https://www.federalreserve.gov/fixture/editorial-schedule',now()-interval '1 day','pending_review',false) returning id"""%sid).splitlines()[0]
 scheduled_sql="select public.review_collected_article('%s',jsonb_build_object('status','scheduled','scheduled_at',now()+interval '12 seconds'),true,true)"%schedule_id
 denied(as_user(member_id,scheduled_sql))
 assert sql("select status from news_articles where id='%s'"%schedule_id)=="pending_review"
 denied(as_user(reviewer_id,"update public.news_articles set status='published' where id='%s'"%schedule_id))
 denied(as_user(reviewer_id,scheduled_sql.replace(",true,true)",",true,false)")))
 assert sql("select status from news_articles where id='%s'"%schedule_id)=="pending_review"
 sql(as_user(reviewer_id,scheduled_sql))
 assert sql("select count(*) from fx_editorial_private.attestations where article_id='%s' and reviewer_id='%s' and decision='scheduled' and accuracy_confirmed and rights_confirmed"%(schedule_id,reviewer_id))=="1"
 assert sql("select status from news_articles where id='%s'"%schedule_id)=="scheduled"
 # No early publication, no direct unreviewed material edit, and no member approval.
 denied("set role service_role; update public.news_articles set status='published' where id='%s'"%schedule_id)
 denied("set role service_role; update public.news_articles set title='Unapproved revised title' where id='%s'"%schedule_id)
 sql("set role service_role; select public.publish_due_content()")
 assert sql("select status from news_articles where id='%s'"%schedule_id)=="scheduled"
 sql("select pg_sleep(greatest(0,extract(epoch from ((select scheduled_at from news_articles where id='%s')-clock_timestamp())))+0.2)"%schedule_id)
 sql("update news_sources set collection_permitted=false where id='%s'"%sid)
 denied("set role service_role; update public.news_articles set status='published' where id='%s'"%schedule_id)
 assert sql("select status from news_articles where id='%s'"%schedule_id)=="scheduled"
 sql("update news_sources set collection_permitted=true where id='%s'"%sid)
 sql("set role service_role; select public.publish_due_content()")
 assert sql("select count(*) from news_articles where id='%s' and status='published' and published_at is not null"%schedule_id)=="1"
 assert sql("select count(*) from fx_editorial_private.attestations a join news_articles n on n.id=a.article_id where a.article_id='%s' and a.decision='scheduled' and a.version=fx_editorial_private.version(n)"%schedule_id)=="1"
 sql("set role service_role; select public.publish_due_content()")
 assert sql("select count(*) from fx_editorial_private.attestations where article_id='%s'"%schedule_id)=="1"
 guest.goto(base+"/news/editorial-schedule-fixture")
 expect(guest.get_by_role("heading",name="Editorial schedule fixture",exact=True)).to_be_visible()
 print("PASS real scheduled publication, early and unauthorized rejection, exact version, revoked source permission and replay")
 # Actual member navigation; all nine currencies, values and timezone conversion.
 cal=base+"/economic-calendar"
 guest.goto(cal+"?range=all")
 # Explicit opt-in only; no audio autoplay or implicit consent.
 sound=guest.get_by_role("button",name="Sound alert: Off",exact=True)
 if sound.count():
  expect(sound).to_have_attribute("aria-pressed","false")
  sound.click()
  enabled=guest.get_by_role("button",name="Sound alert: On",exact=True)
  expect(enabled).to_have_attribute("aria-pressed","true")
  enabled.click()
  expect(sound).to_have_attribute("aria-pressed","false")
 region=guest.get_by_role("region",name="Economic calendar results")
 expect(region.locator("tr[data-currency]")).not_to_have_count(0)
 guest.goto(cal+"?range=all&exact=1&currency=USD&currency=EUR&impact=High&tz=Asia/Kuala_Lumpur")
 guest.get_by_role("button",name="Save filters",exact=True).click()
 expect(guest.get_by_text("Filters saved on this browser.",exact=True)).to_be_visible()
 guest.goto(cal+"?range=all&currency=JPY")
 guest.get_by_role("button",name="Load filters",exact=True).click()
 expect(guest.get_by_role("checkbox",name="Calendar currency USD")).to_be_checked()
 expect(guest.get_by_role("checkbox",name="Calendar currency EUR")).to_be_checked()
 expect(guest.get_by_role("checkbox",name="Calendar currency JPY")).not_to_be_checked()
 expect(guest.get_by_role("combobox",name="Time zone")).to_have_value("Asia/Kuala_Lumpur")
 for c in ["USD","EUR","GBP","AUD","CAD","JPY","CHF","NZD","CNY"]:
  guest.goto(cal+"?range=all&currency="+c)
  rows=guest.locator("tr[data-currency]")
  assert rows.count()>0,c
  assert all(v==c for v in rows.evaluate_all("rs=>rs.map(r=>r.dataset.currency)")),c
 for impact in ["High","Medium","Low"]:
  guest.goto(cal+"?range=all&impact="+impact)
  vals=set(guest.locator("tr[data-impact]").evaluate_all("rs=>rs.map(r=>r.dataset.impact)"))
  assert vals==({"High"} if impact=="High" else {"High","Medium"} if impact=="Medium" else {"High","Medium","Low"}),vals
 for level in ["High","Medium","Low"]:
  guest.goto(cal+"?range=all")
  link=guest.get_by_role("navigation",name="Quick impact filters").get_by_role("link",name=level+" only",exact=True)
  link.click()
  expect(link).to_have_attribute("aria-current","page")
  expect(guest.locator("tr[data-impact]").first).to_be_visible()
  vals=set(guest.locator("tr[data-impact]").evaluate_all("rs=>rs.map(r=>r.dataset.impact)"))
  assert vals=={level},(level,vals,guest.url)
 guest.goto(cal+"?range=all&exact=1&currency=USD&currency=EUR&impact=High&impact=Medium")
 assert guest.locator("tr[data-impact]").count()>0
 assert all(v in ["USD","EUR"] for v in guest.locator("tr[data-currency]").evaluate_all("rs=>rs.map(r=>r.dataset.currency)"))
 assert all(v in ["High","Medium"] for v in guest.locator("tr[data-impact]").evaluate_all("rs=>rs.map(r=>r.dataset.impact)"))
 guest.goto(cal+"?range=all&exact=1&currency=USD")
 assert guest.locator("tr[data-impact]").count()==0
 # Isolated test only: verify actual server rendering of stored series data.
 sql("insert into public.bls_series_history(series,period,observed_value,preliminary,received_at,source_url) values ('UNEMPLOYMENT','2025-10-01',4.0,false,now(),'https://api.bls.gov/publicAPI/v1/timeseries/data/LNS14000000'),('UNEMPLOYMENT','2025-11-01',4.1,true,now(),'https://api.bls.gov/publicAPI/v1/timeseries/data/LNS14000000')")
 guest.goto(cal+"?range=all&currency=USD")
 guest.get_by_role("link",name="Unemployment rate — November",exact=True).click()
 history=guest.get_by_role("region",name="Historical economic observations")
 expect(history).to_be_visible()
 expect(history).to_contain_text("Latest: 4.1")
 expect(history.get_by_role("img",name="Unemployment rate (%) historical observations chart")).to_be_visible()
 # Isolated policy-rate chart fixture: actual stored daily periods, no invented live results.
 sql("insert into public.international_series_history(series,period,observed_value,observation_status,received_at) values ('FIRMMCRTD','2025-11-03',4.1,null,now()),('FIRMMCRTD','2025-11-04',4.2,null,now())")
 guest.goto(cal+"?range=all&currency=AUD")
 guest.get_by_role("link",name="RBA monetary policy decision",exact=True).click()
 international=guest.get_by_role("region",name="Historical economic observations")
 expect(international).to_contain_text("Latest: 4.2")
 expect(international).to_contain_text("2025-11-04")
 expect(international.get_by_role("img",name="RBA cash rate target (%) historical observations chart")).to_be_visible()
 guest.goto(cal+"?range=all&currency=CNY")
 row=guest.locator("tr[data-currency]").filter(has_text="CPI — October (year on year)")
 expect(row.locator("td").nth(5)).to_have_text("0.7%")
 expect(row.locator("td").nth(6)).to_have_text("Unavailable")
 expect(row.locator("td").nth(7)).to_have_text("0.9%")
 for tz,clock in [("Asia/Kuala_Lumpur","21:30"),("Asia/Karachi","18:30"),("America/New_York","08:30")]:
  guest.goto(cal+"?range=all&currency=USD&tz="+tz)
  expect(guest.locator("tr[data-currency]").filter(has_text="CPI — November").locator("td").first).to_contain_text(clock)
 guest.goto(cal+"?window=custom&from=2026-12-09&to=2026-12-10&tz=UTC")
 assert guest.locator("tr[data-currency]").count()>0
 assert all("2026-12-09"<=x<="2026-12-10" for x in guest.locator("tr[data-currency]").evaluate_all("rs=>rs.map(r=>r.dataset.eventDate)"))
 for key,label in [("today","Today"),("tomorrow","Tomorrow"),("yesterday","Yesterday"),("week","This week"),("next_week","Next week")]:
  guest.goto(cal+"?window="+key+"&tz=UTC")
  expect(guest.get_by_role("navigation",name="Calendar date controls").get_by_role("link",name=label,exact=True)).to_have_attribute("aria-current","page")
  today=datetime.now(timezone.utc).date()
  mon=today-timedelta(days=today.weekday())
  lo,hi=(today,today) if key=="today" else (today+timedelta(days=1),)*2 if key=="tomorrow" else (today-timedelta(days=1),)*2 if key=="yesterday" else (mon,mon+timedelta(days=6)) if key=="week" else (mon+timedelta(days=7),mon+timedelta(days=13))
  assert all(lo.isoformat()<=x<=hi.isoformat() for x in guest.locator("tr[data-currency]").evaluate_all("rs=>rs.map(r=>r.dataset.eventDate)"))
 guest.goto(cal+"?range=all&currency=JPY")
 expect(guest.locator("tr[data-currency]").filter(has_text="final day")).to_contain_text("time not recorded")
 member.goto(base+"/dashboard/calendar?range=all")
 member.get_by_role("navigation",name="Calendar date controls").get_by_role("link",name="Next week",exact=True).click()
 assert "/dashboard/calendar?" in member.url
 for width in [390,1440]:
  guest.set_viewport_size({"width":width,"height":900})
  guest.goto(cal+"?range=all")
  assert guest.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),width
 browser.close()
print("PASS: editorial approvals and rejection, public rendering, database readback and calendar navigation/filter/value acceptance")
