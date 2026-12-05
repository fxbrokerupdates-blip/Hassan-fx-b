"""Actual scheduler -> durable email queue -> loopback SMTP receipt with first-attempt failure."""
import os,subprocess,json
from pathlib import Path
from email import policy
from email.parser import BytesParser
from urllib.request import Request,urlopen
from playwright.sync_api import sync_playwright
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
aid=sql("select id from profiles where email='desktop-admin@test.local'")
assert uid and aid
for signature in ("consent_ib_forward(uuid,uuid,text,text,text,text)","cancel_ib_forward(uuid)","review_ib_forward(uuid,boolean)"):
 assert sql(f"select prosecdef from pg_proc where oid='public.{signature}'::regprocedure")=="f"
 assert sql(f"select prosecdef from pg_proc where oid='fx_private.{signature}'::regprocedure")=="t"
 for schema in ("public","fx_private"):
  assert sql(f"select has_function_privilege('anon','{schema}.{signature}','EXECUTE')")=="f"
  assert sql(f"select has_function_privilege('authenticated','{schema}.{signature}','EXECUTE')")=="t"
root=Path(os.environ["FX_NOTIFICATION_EMAIL_CAPTURE"])
sql(f"update notification_preferences set email_enabled=(user_id='{uid}'),trading=true where user_id in ('{uid}','{aid}');update scheduled_jobs set enabled=false where key<>'notifications_dispatch'")
nid=sql("insert into notifications(title,category,channels,audience,status) values('Isolated SMTP notification fixture','trading',array['in_app','email'],jsonb_build_object('type','all'),'draft') returning id")
try:
 sql(f"select deliver_notification('{nid}')")
 d=sql(f"select e.id from notification_email_deliveries e join user_notifications un on un.id=e.user_notification_id where un.notification_id='{nid}' and un.user_id='{uid}'")
 assert d
 assert sql(f"select count(*) from notification_email_deliveries e join user_notifications un on un.id=e.user_notification_id where un.notification_id='{nid}' and un.user_id='{aid}'")=="0"
 def tick():
  sql("update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='notifications_dispatch'")
  req=Request("http://localhost:3100/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
  with urlopen(req,timeout=60) as res:job=next(x for x in json.load(res)["ran"] if x["key"]=="notifications_dispatch")
  assert job["ok"],job
 tick()
 assert sql(f"select status||':'||attempts from notification_email_deliveries where id='{d}'")=="retry:1"
 assert not (root/"received.eml").exists()
 sql(f"update notification_email_deliveries set next_attempt_at=now() where id='{d}'")
 tick()
 outcome=sql(f"select status||':'||attempts||':'||coalesce(response_status::text,'none') from notification_email_deliveries where id='{d}'")
 assert outcome=="sent:2:200",outcome
 m=BytesParser(policy=policy.default).parsebytes((root/"received.eml").read_bytes())
 assert m["To"]=="desktop-member@test.local" and "new notification" in m["Subject"] and "/dashboard/notifications" in m.get_content()
 tick()
 assert (root/"receipt-count").read_text()=="1"
 print("PASS actual isolated SMTP receipt after transient failure, targeting, retry, notification link and duplicate prevention",flush=True)
finally:sql(f"delete from notifications where id='{nid}'")

# Same authorized local recipient and existing provider adapter. The operator
# explicitly configures the loopback fixture only; never use a real contact.
bid=sql("insert into brokers(slug,name,status,is_sample) values('ib-forward-email-fixture','IB Forward Email Fixture','active',false) returning id")
pid=sql(f"insert into ib_programs(broker_id,program_kind,title,description,official_url,commission_basis,active) values('{bid}','ib','IB Forward Email Fixture','Synthetic','https://broker.org/partners','volume',true) returning id")
cid=sql(f"insert into ib_forward_contacts(program_id,recipient,source_url,checked_at,enabled) values('{pid}','desktop-member@test.local','https://broker.org/partners',now(),true) returning id")
# Fixture recipient uses reserved .local; no network transmission.
rid=sql(f"insert into ib_partnership_requests(user_id,program_id,message) values('{uid}','{pid}','Synthetic consented enquiry <private>') returning id")
def as_user(who,q):
 return sql(f"set role authenticated;select set_config('request.jwt.claim.sub','{who}',false);{q}").splitlines()[-1]
try:
 assert as_user(aid,f"select consent_ib_forward('{rid}','{cid}','desktop-member@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic consented enquiry <private>')")=="f"
 assert as_user(uid,f"select consent_ib_forward('{rid}','{cid}','wrong@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic consented enquiry <private>')")=="f"
 with sync_playwright() as pw:
  browser=pw.chromium.launch()
  context=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
  page=context.new_page();page.goto("http://localhost:3100/dashboard/ib")
  privacy=page.get_by_role("button",name="Essential only",exact=True)
  if privacy.is_visible():privacy.click()
  page.get_by_role("region",name="Privacy choices").wait_for(state="hidden",timeout=10000)
  page.get_by_role("checkbox",name="I explicitly consent to forwarding these exact fields to this recipient after staff review.").check()
  page.get_by_role("button",name="Consent to forwarding").click()
  page.get_by_text("Forwarding consent recorded.",exact=False).wait_for(timeout=15000)
  context.close();browser.close()
 assert as_user(uid,f"select consent_ib_forward('{rid}','{cid}','desktop-member@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic consented enquiry <private>')")=="f"
 fid=sql(f"select id from ib_forward_deliveries where request_id='{rid}'")
 assert as_user(aid,f"select review_ib_forward('{fid}',true)")=="f"
 tick()
 assert sql(f"select status||':'||attempts from ib_forward_deliveries where id='{fid}'")=="pending:0"
 assert as_user(uid,"select has_column_privilege('authenticated','public.ib_forward_deliveries','applicant_email','SELECT')")=="f"
 assert as_user(uid,"select has_function_privilege('authenticated','public.claim_ib_forward(text,integer)','EXECUTE')")=="f"
 with sync_playwright() as pw:
  browser=pw.chromium.launch()
  context=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"])
  page=context.new_page();page.goto("http://localhost:3100/admin/ib")
  privacy=page.get_by_role("button",name="Essential only",exact=True)
  if privacy.is_visible():privacy.click()
  page.get_by_role("region",name="Privacy choices").wait_for(state="hidden",timeout=10000)
  article=page.locator("article").filter(has_text="IB Forward Email Fixture")
  article.get_by_label("Moderation decision").select_option("reviewed")
  article.get_by_role("button",name="Save",exact=True).click()
  page.get_by_text("Moderation saved.",exact=True).wait_for(timeout=15000)
  article.get_by_role("button",name="Approve exact forwarding").click()
  page.get_by_text("Forwarding review saved.",exact=False).wait_for(timeout=15000)
  context.close();browser.close()
 assert sql(f"select status from ib_forward_deliveries where id='{fid}'")=="approved"
 # Probe actual dispatch guard in a rolled-back transaction with permissions removed.
 # The real send below must still succeed with the original authorized reviewer.
 for mutation in (f"delete from user_roles where user_id='{aid}'",f"update profiles set status='suspended' where id='{aid}'",f"update profiles set status='suspended' where id='{uid}'"):
  result=sql(f"begin;{mutation};set local role service_role;select ib_forward_allowed('{fid}','desktop-member@test.local');rollback;")
  assert result=="f",result
 assert sql(f"set role service_role;select ib_forward_allowed('{fid}','desktop-member@test.local')")=="t"
 try:
  as_user(uid,f"select review_ib_forward('{fid}',true)")
  raise AssertionError("Ordinary member unexpectedly executed staff review")
 except subprocess.CalledProcessError:
  pass
 print("PASS private IB RPC boundary and live reviewer permission revocation, reviewer and applicant suspension",flush=True)
 tick()
 assert sql(f"select status||':'||attempts from ib_forward_deliveries where id='{fid}'")=="retry:1"
 sql(f"update ib_forward_deliveries set next_attempt_at=now() where id='{fid}'")
 tick()
 assert sql(f"select status||':'||attempts from ib_forward_deliveries where id='{fid}'")=="sent:2"
 m=BytesParser(policy=policy.default).parsebytes((root/"received.eml").read_bytes())
 assert m["To"]=="desktop-member@test.local" and "consented partnership enquiry" in m["Subject"]
 assert "desktop-member@test.local" in m.get_content() and "Synthetic consented enquiry &lt;private&gt;" in m.get_content()
 tick()
 assert (root/"receipt-count").read_text()=="2"
 assert as_user(uid,f"select cancel_ib_forward('{rid}')")=="f"
 # Separate program/request proves cancellation before claim and no extra receipt.
 pid2=sql(f"insert into ib_programs(broker_id,program_kind,title,description,official_url,commission_basis,active) values('{bid}','affiliate','IB Cancel Fixture','Synthetic','https://broker.org/partners','volume',true) returning id")
 cid2=sql(f"insert into ib_forward_contacts(program_id,recipient,source_url,checked_at,enabled) values('{pid2}','desktop-member@test.local','https://broker.org/partners',now(),true) returning id")
 rid2=sql(f"insert into ib_partnership_requests(user_id,program_id,message) values('{uid}','{pid2}','Synthetic cancelled enquiry') returning id")
 try:
  assert as_user(uid,f"select consent_ib_forward('{rid2}','{cid2}','desktop-member@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic cancelled enquiry')")=="t"
  fid2=sql(f"select id from ib_forward_deliveries where request_id='{rid2}'")
  sql(f"update ib_partnership_requests set status='reviewed' where id='{rid2}'")
  assert as_user(aid,f"select review_ib_forward('{fid2}',true)")=="t"
  assert as_user(aid,f"select cancel_ib_forward('{rid2}')")=="f"
  assert as_user(uid,f"select cancel_ib_forward('{rid2}')")=="t"
  tick()
  assert sql(f"select status||':'||attempts from ib_forward_deliveries where id='{fid2}'")=="cancelled:0"
  assert (root/"receipt-count").read_text()=="2"
 finally:
  sql(f"delete from ib_partnership_requests where id='{rid2}';delete from ib_forward_contacts where id='{cid2}';delete from ib_programs where id='{pid2}'")
 print("PASS consented IB forwarding, exact recipient and payload, staff approval, actual isolated SMTP receipt after retry, duplicate prevention and late cancellation refusal",flush=True)
finally:
 sql(f"delete from ib_forward_deliveries where request_id='{rid}';delete from ib_partnership_requests where id='{rid}';delete from ib_forward_contacts where id='{cid}';delete from ib_programs where id='{pid}';delete from brokers where id='{bid}'")
