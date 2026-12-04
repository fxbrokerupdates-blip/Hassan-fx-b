"""Actual isolated browser subscription and provider delivery; no synthetic push event."""
import os,subprocess,json,time,tempfile
from urllib.request import Request,urlopen
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
BASE="http://localhost:3100"
CMD=["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1"]
def sql(q):return subprocess.check_output(CMD+["-c",q],text=True).strip()
uid=sql("select id from profiles where email='desktop-member@test.local'")
assert uid
title="Isolated browser push receipt fixture"
nid=None
with sync_playwright() as p:
    profile=tempfile.TemporaryDirectory(prefix="fx-push-profile-")
    ctx=p.chromium.launch_persistent_context(profile.name,channel="chrome",headless=False,ignore_default_args=["--disable-background-networking"],permissions=["notifications"])
    with open(os.environ["FX_DESKTOP_MEMBER_STATE"]) as state:ctx.add_cookies(json.load(state)["cookies"])
    page=ctx.new_page()
    try:
        page.goto(BASE+"/dashboard/settings")
        button=page.get_by_role("button",name="Enable on this browser")
        info=page.evaluate("""async()=>{const r=await fetch('/api/push',{cache:'no-store'});const d=await r.json();return {status:r.status,available:d.available,reason:d.reason??null,publicKeyPresent:typeof d.publicKey==='string',secure:isSecureContext,notifications:'Notification' in window,push:'PushManager' in window,worker:'serviceWorker' in navigator}}""")
        print("PUSH_PREFLIGHT",json.dumps(info),flush=True)
        assert info["available"],"Push service preflight failed: "+str(info.get("reason"))
        expect(button).to_be_enabled(timeout=15000)
        button.click()
        try:expect(page.get_by_text("Browser notifications enabled.",exact=True)).to_be_visible(timeout=45000)
        except AssertionError:
            print("PUSH_RESULT",page.locator("div").filter(has=page.get_by_role("heading",name="Browser notification devices",exact=True)).filter(has=button).last.get_by_role("status").all_inner_texts(),flush=True)
            print("WORKER_STATE",page.evaluate("""async()=>({permission:Notification.permission,workers:(await navigator.serviceWorker.getRegistrations()).map(r=>({active:r.active?.state??null,installing:r.installing?.state??null,waiting:r.waiting?.state??null})),controlled:!!navigator.serviceWorker.controller})"""),flush=True)
            raise
        assert sql(f"select count(*) from web_push_subscriptions where user_id='{uid}'")=="1"
        print("PASS actual browser PushManager subscription and private persistence",flush=True)
        sql(f"update notification_preferences set trading=true where user_id='{uid}';update scheduled_jobs set enabled=false where key<>'notifications_dispatch';update scheduled_jobs set enabled=true,next_run_at=now()-interval '1 second',locked_until=null where key='notifications_dispatch'")
        nid=sql(f"insert into notifications(title,category,audience,status) values('{title}','trading',jsonb_build_object('type','user','user_id','{uid}'),'draft') returning id")
        assert sql(f"select deliver_notification('{nid}')")=="1"
        req=Request(BASE+"/api/cron/run",headers={"Authorization":"Bearer "+os.environ["CRON_SECRET"]})
        with urlopen(req,timeout=60) as response:result=json.load(response)
        job=next(x for x in result["ran"] if x["key"]=="notifications_dispatch")
        assert job["ok"] and job["details"]["web_push_sent"]==1,"Provider did not accept actual delivery"
        page.wait_for_function("""async()=>{const r=await navigator.serviceWorker.ready;const ns=await r.getNotifications();return ns.some(n=>n.title==='FX Broker Updates'&&n.data?.url==='/dashboard/notifications')}""",timeout=60000)
        print("PASS actual provider delivery received by browser service worker",flush=True)
        page.get_by_role("button",name="Disable this browser").click()
        expect(page.get_by_text("Notifications disabled on this browser.",exact=True)).to_be_visible(timeout=15000)
        assert sql(f"select count(*) from web_push_subscriptions where user_id='{uid}'")=="0"
        assert page.evaluate("async()=>!(await (await navigator.serviceWorker.ready).pushManager.getSubscription())")
        print("PASS actual browser unsubscribe and database removal",flush=True)
        # OS-level click cannot be certified from this headless run; do not synthesize it.
    finally:
        if nid:sql(f"delete from notifications where id='{nid}' and title='{title}'")
        sql(f"select unregister_web_push('{uid}',null,true)")
        ctx.close()
        profile.cleanup()
