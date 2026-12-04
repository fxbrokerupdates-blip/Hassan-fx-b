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
