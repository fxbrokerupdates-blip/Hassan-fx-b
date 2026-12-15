"""Additional real Auth provider + settings acceptance on disposable PostgreSQL 17."""
import os,json,urllib.request,urllib.error,uuid,subprocess
BASE=os.environ["NEXT_PUBLIC_SUPABASE_URL"]; assert BASE=="http://localhost:54321"
KEY=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
def req(path,token=None,method="GET",body=None):
 h={"apikey":KEY,"Authorization":"Bearer "+(token or KEY),"Content-Type":"application/json","Prefer":"return=representation"}
 try:
  with urllib.request.urlopen(urllib.request.Request(BASE+path,headers=h,method=method,data=None if body is None else json.dumps(body).encode()),timeout=15) as r:
   raw=r.read();return r.status,json.loads(raw) if raw else None
 except urllib.error.HTTPError as e:
  raw=e.read();return e.code,json.loads(raw) if raw else None
def ok(path,token=None,method="GET",body=None):
 code,data=req(path,token,method,body);assert 200<=code<300,(path,code,data);return data
def no(path,token=None,method="POST",body=None):
 code,data=req(path,token,method,body);assert code in (400,401,403,404,422),(path,code,data)
def rpc(name,token,body):return ok("/rest/v1/rpc/"+name,token,"POST",body)
def sql(q):return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-Atc",q],text=True).strip()
def login(email):return ok("/auth/v1/token?grant_type=password",None,"POST",{"email":email,"password":"IsolatedTest!12345"})
def sign(name):
 email=name+"@example.invalid"
 r=ok("/auth/v1/signup",None,"POST",{"email":email,"password":"IsolatedTest!12345","data":{"full_name":name,"terms_accepted":True}})
 return str(uuid.UUID((r.get("user") or r)["id"])),email
def log(msg):print("PASS "+msg,flush=True)
assert 170000<=int(sql("show server_version_num"))<180000
log("PostgreSQL 17 server version verified")
admin=login("admin@example.invalid");adm=admin["access_token"]
editor=login("editor@example.invalid")["access_token"]
member=login("member-b@example.invalid")["access_token"]
target,email=sign("qa-lifecycle-target")
a=login(email); b=login(email); at=a["access_token"]; bt=b["access_token"]
assert rpc("fx_active_session",at,{}) is True
assert rpc("fx_active_session",bt,{}) is True
def life(action,token=adm,id=target):return rpc("fx_admin_account_lifecycle",token,{"p_target":id,"p_action":action})
def reject(action,token,id=target):no("/rest/v1/rpc/fx_admin_account_lifecycle",token,body={"p_target":id,"p_action":action})
for token in (None,member,editor,adm[:-8]+"badtoken"):reject("suspend",token)
superid=sql("select id from profiles where email='super@example.invalid'");adminid=sql("select id from profiles where email='admin@example.invalid'")
reject("suspend",adm,superid);reject("revoke_sessions",adm,adminid)
assert life("suspend")["ok"]
assert sql("select count(*) from auth.users where id='"+target+"' and banned_until>now()")=="1"
assert sql("select count(*) from auth.sessions where user_id='"+target+"'")=="0"
no("/auth/v1/token?grant_type=password",None,body={"email":email,"password":"IsolatedTest!12345"})
for old in (a,b):
 no("/auth/v1/token?grant_type=refresh_token",None,body={"refresh_token":old["refresh_token"]})
 assert rpc("fx_active_session",old["access_token"],{}) is False
 assert ok("/rest/v1/profiles?id=eq."+target,old["access_token"])==[]
log("real Auth-provider ban, both sessions revoked, login and refresh denied")
assert life("restore")["ok"]
assert sql("select count(*) from auth.users where id='"+target+"' and banned_until is null")=="1"
for old in (a,b):
 assert rpc("fx_active_session",old["access_token"],{}) is False
 no("/auth/v1/token?grant_type=refresh_token",None,body={"refresh_token":old["refresh_token"]})
fresh=login(email);assert rpc("fx_active_session",fresh["access_token"],{}) is True
log("account restoration requires new login; old access and refresh tokens remain revoked")
assert life("revoke_sessions")["sessions_revoked"]>=1
assert rpc("fx_active_session",fresh["access_token"],{}) is False
no("/auth/v1/token?grant_type=refresh_token",None,body={"refresh_token":fresh["refresh_token"]})
assert rpc("fx_active_session",login(email)["access_token"],{}) is True
audit=rpc("fx_admin_module_rows",adm,{"p_module":"audit"})
assert all(any(x["resource_id"]==target and x["action"]==action and x["actor_id"]==adminid for x in audit) for action in ("suspend","restore","revoke_sessions"))
log("standalone session revocation and trusted audit provenance")
settings=rpc("fx_admin_module_rows",adm,{"p_module":"settings"})
expected={"site.general","site.theme","site.seo","site.footer","site.legal","site.maintenance","site.registration","content.access"}
assert {r["key"] for r in settings}==expected
def setv(key,val,token=adm):return rpc("fx_admin_module_update",token,{"p_module":"settings","p_id":key,"p_values":{"value":val}})
def rejectv(key,val,token=adm):no("/rest/v1/rpc/fx_admin_module_update",token,body={"p_module":"settings","p_id":key,"p_values":{"value":val}})
updates={"site.general":("tagline","QA temporary tagline"),"site.theme":("primary_gold","#123456"),"site.seo":("default_title","QA temporary title"),"site.footer":("description","QA footer text"),"site.legal":("about","QA legal text"),"content.access":("guest_preview",False)}
for r in settings:
 key=r["key"]
 if key not in updates:continue
 old=r["value"];field,val=updates[key];changed=dict(old);changed[field]=not old[field] if key=="content.access" else val
 invalid=dict(changed);invalid[field]=None
 rejectv(key,invalid);rejectv(key,changed,editor);rejectv(key,changed,member);rejectv(key,changed,None)
 assert setv(key,changed)["ok"]
 assert next(x["value"] for x in rpc("fx_admin_module_rows",adm,{"p_module":"settings"}) if x["key"]==key)==changed
 assert setv(key,old)["ok"]
 assert next(x["value"] for x in rpc("fx_admin_module_rows",adm,{"p_module":"settings"}) if x["key"]==key)==old
 log(key+" validated save, reload, unauthorized denial and restoration")
rejectv("site.catalog_version",{"version":2})
log("protected catalog marker cannot be changed")
# Write ephemeral real JWTs for the local collector authorization test; never emit credentials.
with open("/tmp/fx-assignment002d-tokens.json","w") as f:json.dump({"admin":adm,"member":member,"editor":editor},f)
os.chmod("/tmp/fx-assignment002d-tokens.json",0o600)
print("PASS Assignment 002-D real authenticated account lifecycle and general settings",flush=True)
