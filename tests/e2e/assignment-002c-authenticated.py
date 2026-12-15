"""Real GoTrue + PostgREST + PostgreSQL tests; loopback only; no email delivery."""
import os,json,urllib.request,urllib.error,uuid,subprocess,datetime
BASE=os.environ["NEXT_PUBLIC_SUPABASE_URL"]
assert BASE=="http://localhost:54321"
KEY=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
SERVICE=os.environ["SUPABASE_SERVICE_ROLE_KEY"]
def request(path,token=None,method="GET",body=None,prefer=None):
    assert path.startswith(("/auth/v1/","/rest/v1/"))
    headers={"apikey":KEY,"Authorization":"Bearer "+(token or KEY),"Content-Type":"application/json"}
    if prefer:headers["Prefer"]=prefer
    req=urllib.request.Request(BASE+path,headers=headers,method=method,data=None if body is None else json.dumps(body).encode())
    try:
        with urllib.request.urlopen(req,timeout=15) as r:
            raw=r.read();return r.status,json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raw=e.read()
        try:data=json.loads(raw)
        except ValueError:data=raw.decode()[:200]
        return e.code,data
def ok(path,token=None,method="GET",body=None,prefer=None):
    code,data=request(path,token,method,body,prefer)
    assert 200<=code<300,(path,code,str(data)[:500]);return data
def denied(path,token,method="POST",body=None):
    code,data=request(path,token,method,body)
    assert code in (400,401,403,404,422),(path,code,str(data)[:300])
def sql(q):
    return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
def rpc(name,token,body):return ok("/rest/v1/rpc/"+name,token,"POST",body)
def rows(t,token,query=""):return ok("/rest/v1/"+t+"?"+query,token)
def post(t,token,body,prefer="return=representation"):return ok("/rest/v1/"+t,token,"POST",body,prefer)
def patch(t,token,query,body):return ok("/rest/v1/"+t+"?"+query,token,"PATCH",body,"return=representation")
def sign(name,role=None):
    email=name+"@example.invalid";pw="IsolatedTest!12345"
    data=ok("/auth/v1/signup",None,"POST",{"email":email,"password":pw,"data":{"full_name":name,"terms_accepted":True}})
    user=data.get("user") or data;uid=str(uuid.UUID(user["id"]))
    if role:sql("insert into public.user_roles(user_id,role_key) values ('"+uid+"','"+role+"') on conflict do nothing")
    result=ok("/auth/v1/token?grant_type=password",None,"POST",{"email":email,"password":pw})
    assert result["access_token"] and result["refresh_token"]
    return uid,result["access_token"],result["refresh_token"],email
def passed(msg):print("PASS "+msg,flush=True)
a,at,ar,ae=sign("member-a")
b,bt,br,be=sign("member-b")
admin,adm,_,_=sign("admin","administrator")
editor,ed,_,_=sign("editor","editor")
creator,cr,_,_=sign("creator","content_creator")
analyst,an,_,_=sign("analyst","analytics_viewer")
superid,su,_,_=sign("super","super_admin")
assert ok("/auth/v1/user",at)["id"]==a
passed("real registration, login and verified user token")
ref=ok("/auth/v1/token?grant_type=refresh_token",None,"POST",{"refresh_token":ar});at=ref["access_token"]
assert ok("/auth/v1/user",at)["id"]==a
denied("/auth/v1/user",at[:-6]+"broken","GET")
passed("real session refresh and tampered JWT rejection")
# No SMTP: generate recovery token through the actual Auth admin endpoint, then verify it.
link=ok("/auth/v1/admin/generate_link",SERVICE,"POST",{"type":"recovery","email":ae})
props=link.get("properties",link)
token=props.get("hashed_token")
assert token
recovery=ok("/auth/v1/verify",None,"POST",{"type":"recovery","token_hash":token})
ok("/auth/v1/user",recovery["access_token"],"PUT",{"password":"NewIsolatedPass!123"})
new=ok("/auth/v1/token?grant_type=password",None,"POST",{"email":ae,"password":"NewIsolatedPass!123"});at=new["access_token"]
passed("real recovery token verification and password change without email")
# Seed only synthetic test rows, no production credentials.
bid="20000000-0000-4000-8000-000000000001"
nid="20000000-0000-4000-8000-000000000002"
sid="20000000-0000-4000-8000-000000000003"
nav="20000000-0000-4000-8000-000000000004"
foot="20000000-0000-4000-8000-000000000005"
ad="20000000-0000-4000-8000-000000000006"
note="20000000-0000-4000-8000-000000000007"
sql("insert into public.brokers(id,slug,name,website_url,status) values ('"+bid+"','qa-real-broker','QA Broker','https://example.invalid','active');"
"insert into public.news_articles(id,slug,title,news_type,status) values ('"+nid+"','qa-real-article','QA Article','broker','published');"
"insert into public.news_sources(id,name,feed_url,source_type,collection_permitted) values ('"+sid+"','QA Source','https://example.invalid/feed','public',true);"
"insert into public.navigation_items(id,label,href) values ('"+nav+"','QA nav','/news');"
"insert into public.footer_sections(id,column_key,title) values ('"+foot+"','qa-col','QA footer');"
"insert into public.advertisements(id,advertiser,campaign_name,destination_url,placement) values ('"+ad+"','QA','QA campaign','https://example.invalid','home_banner');"
"insert into public.notifications(id,title,category) values ('"+note+"','QA note','account');"
"insert into public.user_notifications(notification_id,user_id) values ('"+note+"','"+a+"')")
assert patch("profiles",at,"id=eq."+a,{"full_name":"QA Updated"})[0]["full_name"]=="QA Updated"
assert patch("profiles",at,"id=eq."+b,{"full_name":"Wrong"})==[]
denied("/rest/v1/profiles?id=eq."+a,at,"PATCH",{"status":"suspended"})
passed("profile persistence and protected field / cross-account rejection")
post("favourite_brokers",at,{"user_id":a,"broker_id":bid},"return=minimal")
assert rows("favourite_brokers",at,"select=broker_id&user_id=eq."+a)[0]["broker_id"]==bid
assert rows("favourite_brokers",bt,"select=broker_id")==[]
denied("/rest/v1/favourite_brokers",bt,body={"user_id":a,"broker_id":bid})
passed("favourite brokers real persistence and ownership")
payloads={
 "saved_content":{"user_id":a,"content_type":"article","content_id":nid,"title":"QA Article"},
 "personal_watchlist":{"user_id":a,"symbol":"EURUSD"},
 "personal_trade_journal":{"user_id":a,"symbol":"XAUUSD","side":"buy","opened_at":"2026-01-01T00:00:00Z","entry_price":2000,"lots":0.1,"currency":"USD"},
 "personal_trading_plan":{"user_id":a,"plan":"QA plan","account_currency":"USD"},
 "personal_alert_rules":{"user_id":a,"symbol":"EURUSD","direction":"above","threshold":1.2}}
for t,p in payloads.items():
    post(t,at,p)
    assert len(rows(t,at))==1 and rows(t,bt)==[],t
    denied("/rest/v1/"+t,bt,body=p)
    passed(t+" real database persistence and isolation")
n=rows("user_notifications",at)[0];assert n["notification_id"]==note and rows("user_notifications",bt)==[]
assert patch("user_notifications",at,"id=eq."+n["id"],{"read_at":"2026-01-01T00:00:00Z"})[0]["read_at"]
passed("notification ownership and read status persistence")
# Additional active broker and separate member-B notification for the browser journeys.
sql("insert into public.brokers(id,slug,name,website_url,status) values ('20000000-0000-4000-8000-000000000009','qa-browser-active','QA Active Browser Broker','https://example.invalid','active'); insert into public.notifications(id,title,category) values ('20000000-0000-4000-8000-000000000010','QA Browser notification','account'); insert into public.user_notifications(notification_id,user_id) values ('20000000-0000-4000-8000-000000000010','"+b+"')")
def update(module,id,values,token=adm):return rpc("fx_admin_module_update",token,{"p_module":module,"p_id":id,"p_values":values})
def get(module,token=adm):return rpc("fx_admin_module_rows",token,{"p_module":module})
def reject(module,id,values,token):denied("/rest/v1/rpc/fx_admin_module_update",token,body={"p_module":module,"p_id":id,"p_values":values})
for token in (None,at,an):
    reject("brokers",bid,{"name":"Unauthorized"},token)
assert update("brokers",bid,{"name":"QA edited"},ed)["ok"]
assert any(r["id"]==bid and r["name"]=="QA edited" for r in get("brokers",ed))
reject("brokers",bid,{"is_sample":True},adm)
passed("broker edit, scoped staff access, protected fields")
assert update("sources",sid,{"refresh_minutes":30,"enabled":True})["ok"]
assert any(r["id"]==sid and r["enabled"] for r in get("sources"))
reject("sources",sid,{"auto_publish":True},adm)
passed("source configuration persistence and protected rights")
for module,id,values in [("navigation",nav,{"label":"QA nav edited"}),("footer",foot,{"title":"QA footer edited","items":[{"label":"News","href":"/news"}]}),("ads",ad,{"headline":"QA advert","is_active":True}),("settings","site.maintenance",{"value":{"enabled":False,"message":"QA message"}})]:
    assert update(module,id,values)["ok"]
    assert any(str(r.get("id",r.get("key")))==id and all(r[k]==v for k,v in values.items()) for r in get(module))
    reject(module,id,values,ed)
    passed(module+" authorized update, reload and scoped denial")
reject("navigation",nav,{"href":"javascript:alert(1)"},adm)
assert any(r["id"]==nav and r["href"]=="/news" for r in get("navigation"))
passed("unsafe link rejected, previous database value preserved")
assert update("users",b,{"status":"suspended"})["ok"]
assert rows("personal_watchlist",bt)==[]
denied("/rest/v1/personal_watchlist",bt,body={"user_id":b,"symbol":"EURUSD"})
reject("users",superid,{"status":"suspended"},adm)
reject("users",admin,{"status":"suspended"},adm)
assert update("users",b,{"status":"active"})["ok"]
passed("suspended stale-token write denial and protected administrators")
denied("/rest/v1/rpc/log_admin_action",ed,body={"p_action":"forged","p_resource":"brokers"})
denied("/rest/v1/rpc/fx_trusted_admin_audit",adm,body={"p_actor":admin,"p_action":"forged","p_resource":"brokers","p_resource_id":bid,"p_summary":{},"p_result":"success"})
assert any(r["resource_id"]==bid and r["actor_id"]==editor for r in get("audit"))
passed("atomic audit provenance and forged audit rejection")
# Actual analytics rows, not empty-result-only checks.
sql("insert into public.visitor_presence(presence_key,user_id,last_interaction_at) values ('qa-live','"+a+"',now()); insert into public.daily_user_activity(user_id,day,sessions,score,is_active_day) values ('"+a+"',current_date-1,1,10,true)")
live_limited=next(x for x in rpc("get_live_visitors",an,{"p_online_seconds":150}) if x["presence_key"]=="qa-live")
live_pii=next(x for x in rpc("get_live_visitors",adm,{"p_online_seconds":150}) if x["presence_key"]=="qa-live")
assert live_limited["full_name"] is None and live_limited["email"] is None
assert live_pii["full_name"]=="QA Updated" and live_pii["email"]==ae
yesterday=(datetime.date.today()-datetime.timedelta(days=1)).isoformat()
rankargs={"p_from":yesterday,"p_to":yesterday,"p_metric":"score","p_limit":20}
assert next(x for x in rpc("get_leaderboard",an,rankargs) if x["user_id"]==a)["full_name"] is None
assert next(x for x in rpc("get_leaderboard",adm,rankargs) if x["user_id"]==a)["full_name"]=="QA Updated"
assert sql("select extensions.similarity('test','test')=1")=="t"
passed("actual analytics PII masking, ranking and relocated extension compatibility")
assert isinstance(rpc("analytics_timeseries",an,{"p_from":"2026-01-01T00:00:00Z","p_to":"2026-01-02T00:00:00Z","p_bucket":"day"}),list)
denied("/rest/v1/rpc/analytics_timeseries",at,body={"p_from":"2026-01-01T00:00:00Z","p_to":"2026-01-02T00:00:00Z","p_bucket":"day"})
denied("/rest/v1/rpc/compute_retention_cohorts",an,body={"p_type":"week","p_count":1000})
denied("/rest/v1/news_articles?id=eq."+nid,cr,"PATCH",{"title":"Unauthorized published edit"})
assert patch("news_articles",ed,"id=eq."+nid,{"title":"QA approved edit"})[0]["title"]=="QA approved edit"
passed("analytics permission, retention limit and published-article guard")
assert update("brokers",bid,{"status":"archived"})["ok"]
reject("brokers",bid,{"status":"active"},adm)
passed("broker archive persisted, unapproved activation refused")
approved="20000000-0000-4000-8000-000000000008"
sql("insert into public.brokers(id,slug,name,website_url,status,last_verified_at) values ('"+approved+"','admirals','QA approved snapshot','https://example.invalid','archived',now())")
assert update("brokers",approved,{"status":"active"})["ok"]
reject("brokers",approved,{"name":"Unreviewed change"},adm)
assert update("brokers",approved,{"status":"archived"})["ok"]
assert update("brokers",approved,{"name":"Updated QA snapshot"})["ok"]
assert sql("select (last_verified_at is null)::text from brokers where id='"+approved+"'")=="true"
reject("brokers",approved,{"status":"active"},adm)
passed("approved shortlist reactivation and changed snapshot invalidation")
health=get("intelligence")
assert any(r["provider"]=="QA intelligence provider" and r["last_success"] for r in health)
assert any(r["provider"]=="QA macro provider" and r["last_error"]=="QA synthetic failure" for r in health)
denied("/rest/v1/rpc/fx_admin_module_rows",at,body={"p_module":"intelligence"})
passed("collector health retrieval and unauthorized rejection on isolated stored observations")

# GoTrue logout revokes refresh token; an already issued access token can live until expiry.
ok("/auth/v1/logout",at,"POST")
denied("/auth/v1/token?grant_type=refresh_token",None,body={"refresh_token":new["refresh_token"]})
passed("real logout and refresh-token revocation")
print("PASS authenticated API and PostgreSQL integration",flush=True)
