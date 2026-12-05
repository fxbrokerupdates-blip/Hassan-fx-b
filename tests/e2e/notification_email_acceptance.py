"""Actual scheduler -> durable email queue -> loopback SMTP receipt with first-attempt failure."""
import os,subprocess,json
from pathlib import Path
from email import policy
from email.parser import BytesParser
from urllib.request import Request,urlopen
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
aid=sql("select id from profiles where email='desktop-admin@test.local'")
assert uid and aid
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
 assert as_user(uid,f"select consent_ib_forward('{rid}','{cid}','desktop-member@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic consented enquiry <private>')")=="t"
 assert as_user(uid,f"select consent_ib_forward('{rid}','{cid}','desktop-member@test.local','https://broker.org/partners','desktop-member@test.local','Synthetic consented enquiry <private>')")=="f"
 fid=sql(f"select id from ib_forward_deliveries where request_id='{rid}'")
 assert as_user(aid,f"select review_ib_forward('{fid}',true)")=="f"
 tick()
 assert sql(f"select status||':'||attempts from ib_forward_deliveries where id='{fid}'")=="pending:0"
 sql(f"update ib_partnership_requests set status='reviewed' where id='{rid}'")
 assert as_user(aid,f"select review_ib_forward('{fid}',true)")=="t"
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
 print("PASS consented IB forwarding, exact recipient and payload, staff approval, actual isolated SMTP receipt after retry, duplicate prevention and late cancellation refusal",flush=True)
finally:
 sql(f"delete from ib_forward_deliveries where request_id='{rid}';delete from ib_partnership_requests where id='{rid}';delete from ib_forward_contacts where id='{cid}';delete from ib_programs where id='{pid}';delete from brokers where id='{bid}'")
