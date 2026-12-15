"""Isolated browser contract tests. SDK and external network are fixtures, never production."""
import json, pathlib, os, re, sys
from urllib.parse import urlsplit,parse_qs
from datetime import datetime,timezone
from playwright.sync_api import sync_playwright
BASE="http://127.0.0.1:8766"
# Reuse the existing approved public fixture inventory without running its suite.
source=pathlib.Path("tests/e2e/static-premium-acceptance.py").read_text()
fixture={}
os.environ["QA_BASE"]=BASE
exec(source.split("with sync_playwright() as p:")[0],fixture)
ARTICLE=dict(id="00000000-0000-4000-8000-000000000001",slug="qa-old-article",title="QA old article",summary="Fixture summary",content="Fixture content",status="published",news_type="broker",published_at="2026-01-01T00:00:00Z",source_name="Fixture",is_sample=False)
SDK=r"""
window.supabase={createClient(){
let user=null,sub=null;const role=()=>localStorage.getItem('qaRole')||'member';
const identity=()=>({id:'qa-user',email:'qa@example.invalid'});
const session=()=>localStorage.getItem('qaSession')==='yes'?{user:identity()}:null;
const auth={getSession:async()=>({data:{session:session()}}),getUser:async()=>({data:{user:session()?.user||null}}),
onAuthStateChange(fn){sub=fn;window.qaRecovery=()=>{localStorage.setItem('qaSession','yes');fn('PASSWORD_RECOVERY',session())};return {data:{subscription:{unsubscribe(){}}}}},
signUp:async()=>({data:{session:null}}),signInWithPassword:async({password})=>{if(password!=='FixturePass123')return {error:{message:'Invalid login credentials'}};localStorage.setItem('qaSession','yes');sub?.('SIGNED_IN',session());return {data:{session:session()}}},
resetPasswordForEmail:async()=>{localStorage.setItem('qaReset','requested');return {}},updateUser:async()=>{localStorage.setItem('qaReset','updated');return {}},
signOut:async()=>{localStorage.removeItem('qaSession');sub?.('SIGNED_OUT',null);return {}}};
function from(table){let filters=[],operation='select',payload,single=false,chain;
let db=JSON.parse(localStorage.getItem('qaDb')||'{}');
const initial={profiles:[{id:'qa-user',full_name:'QA Member',email:'qa@example.invalid',status:'active'}],user_roles:[{user_id:'qa-user',role_key:role()}],user_notifications:[{id:'qa-note',user_id:'qa-user',read_at:null,created_at:'2026-01-01',notifications:{title:'QA notice',body:'Test only',category:'account'}}]};
function execute(){let rows=db[table]||initial[table]||[],matches=r=>filters.every(([k,v])=>r[k]===v),out;
if(operation==='select'){out=rows.filter(matches)}
if(operation==='insert'||operation==='upsert'){let p={id:crypto.randomUUID(),created_at:new Date().toISOString(),enabled:true,...payload};let k=table==='personal_trading_plan'?['user_id']:table==='personal_watchlist'?['user_id','symbol']:table==='saved_content'?['user_id','content_id','content_type']:[];let existing=k.length?rows.find(r=>k.every(x=>r[x]===p[x])):null;if(existing)Object.assign(existing,payload);else rows.push(p);out=[existing||p]}
if(operation==='update'){out=rows.filter(matches);out.forEach(r=>Object.assign(r,payload))}
if(operation==='delete'){out=rows.filter(matches);rows=rows.filter(r=>!matches(r))}
if(operation!=='select'){db[table]=rows;localStorage.setItem('qaDb',JSON.stringify(db))}
return {data:single?out?.[0]||null:out||[],count:(out||[]).length,error:null}}
chain=new Proxy({}, {get(_,k){if(k==='then')return (resolve,reject)=>Promise.resolve(execute()).then(resolve,reject);if(k==='single'||k==='maybeSingle')return ()=>{single=true;return chain};if(k==='eq'||k==='is')return (a,b)=>{filters.push([a,b]);return chain};if(['insert','upsert','update','delete'].includes(k))return p=>{operation=k;payload=p;return chain};return ()=>chain}});return chain}
return {auth,from,rpc:async name=>({data:name==='is_staff'?role()!=='member':role()==='administrator'?["dashboard.view","users.view","news.view","news.edit","news.publish","sources.manage","health.view","prompts.manage","scripts.manage","ai.use_admin","brokers.manage","content_reports.manage","notifications.manage","homepage.manage","analytics.view","settings.manage"]:role()==='editor'?['dashboard.view','news.view','news.edit','news.publish','brokers.manage','content_reports.manage']:[],error:null})}}};
"""
def intercept(route):
    u=urlsplit(route.request.url)
    if "supabase-js@" in u.path:
        return route.fulfill(status=200,content_type="application/javascript",body=SDK)
    if u.path.endswith("/rest/v1/news_articles"):
        q=parse_qs(u.query)
        data=[ARTICLE]
        if q.get("slug",[""])[0].startswith("eq.") and q["slug"][0]!="eq.qa-old-article":data=[]
        if q.get("title",[""])[0]=="ilike.*absent*":data=[]
        return route.fulfill(status=200,content_type="application/json",headers={"Access-Control-Allow-Origin":"*"},body=json.dumps(data))
    fixture["intercept"](route)
results=[]
def check(name,fn):
    try: fn();results.append((name,True));print("PASS",name,flush=True)
    except Exception as e:results.append((name,False));print("FAIL",name,str(e)[:500],flush=True)
def require(x): assert x
def go(p,path,selector):
    p.goto(BASE+"/pages/#"+path,wait_until="domcontentloaded")
    p.locator(selector).first.wait_for(state="visible",timeout=12000)
def text(p,selector,expected):p.locator(selector).filter(has_text=expected).first.wait_for(timeout=8000)
def login(p):
    go(p,"/login","[data-auth-form]");p.fill("[name=email]","qa@example.invalid");p.fill("[name=password]","FixturePass123");p.locator("[data-auth-form] button").click();p.locator(".ws-member-enterprise").wait_for(timeout=15000)
with sync_playwright() as pw:
    b=pw.chromium.launch()
    for width in (390,1440):
        c=b.new_context(viewport={"width":width,"height":900});c.route("**/*",intercept);p=c.new_page();p.set_default_timeout(8000)
        label=str(width)+" "
        for path,selector in [("/","#v2-home-brokers"),("/brokers",".bd-table tbody tr"),("/brokers/qa-broker-01",".bp-hero"),("/brokers/compare?selected=qa-broker-01,qa-broker-02",".bc-table"),("/economic-calendar","#fx-calendar"),("/news",".fxclassic"),("/news/qa-old-article",".na-reader")]:
            def public(path=path,selector=selector):
                go(p,path,selector);require(p.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"))
            check(label+"public "+path,public)
        def links():
            go(p,"/","#v2-home-brokers");require(p.locator("#nav a[href]").count()>0);require(p.locator("#footer a[href]").count()>0)
        check(label+"nav/footer links present",links)
        def registration():
            go(p,"/signup","[data-auth-form]");p.fill("[name=full_name]","Fixture User");p.fill("[name=email]","qa@example.invalid");p.fill("[name=password]","FixturePass123");p.check("[name=terms]");p.locator("[data-auth-form] button").click();text(p,"[data-message]","Check your email")
        check(label+"registration confirmation UI",registration)
        def recovery():
            go(p,"/forgot-password","[data-auth-form]");p.fill("[name=email]","qa@example.invalid");p.locator("[data-auth-form] button").click();text(p,"[data-message]","If the email is registered");require(p.evaluate("localStorage.getItem('qaReset')")== "requested")
            go(p,"/reset-password","[data-auth-form]");p.fill("[name=password]","FixturePass123");p.locator("[data-auth-form] button").click();text(p,"[data-message]","Open a valid password reset link")
        check(label+"password recovery request and invalid reset",recovery)
        check(label+"login",lambda:login(p))
        def profile():
            go(p,"/dashboard/profile","[data-profile]");p.fill("[name=full_name]","QA Updated");p.locator("[data-profile] button").click();text(p,"[data-message]","Profile saved");p.reload();p.locator("[data-profile]").wait_for();require(p.input_value("[name=full_name]")=="QA Updated")
        check(label+"profile persistence contract",profile)
        def favourites():
            go(p,"/dashboard/brokers","[data-follow]");p.locator("[data-follow]").first.click();p.get_by_role("button",name="Unfollow").first.wait_for();p.reload();p.get_by_role("button",name="Unfollow").first.wait_for();p.get_by_role("button",name="Unfollow").first.click();p.get_by_role("button",name="Follow broker").first.wait_for()
        check(label+"favourite broker follow/unfollow",favourites)
        def watchlist():
            go(p,"/dashboard/watchlist","[data-personal-form]");p.locator("[data-personal-form] button").click();text(p,"[data-personal-list]","EURUSD");p.reload();text(p,"[data-personal-list]","EURUSD")
        check(label+"watchlist save and reload",watchlist)
        def plan():
            go(p,"/dashboard/plan","[data-plan]");p.fill("[name=balance]","1000");p.fill("[name=risk]","1");p.fill("[name=plan]","Fixture plan");p.locator("[data-plan] button").click();text(p,"[data-personal-status]","Trading plan saved");p.reload();p.locator("[data-plan]").wait_for();p.wait_for_function("document.querySelector('[name=plan]').value==='Fixture plan'")
        check(label+"trading plan persistence",plan)
        def journal():
            go(p,"/dashboard/journal","[data-journal]");p.fill("[name=symbol]","XAUUSD");p.fill("[name=entry]","2000");p.fill("[name=lots]","0.1");p.locator("[data-journal] button.btn.gold").click();text(p,"[data-personal-list]","XAUUSD");p.reload();text(p,"[data-personal-list]","XAUUSD")
        check(label+"journal save and reload",journal)
        def alerts():
            go(p,"/dashboard/alerts","[data-alert]");p.fill("[name=threshold]","1.2");p.locator("[data-alert] button").click();text(p,"[data-personal-list]","EURUSD");p.reload();text(p,"[data-personal-list]","EURUSD")
        check(label+"personal rule save and reload",alerts)
        def saved():
            go(p,"/dashboard/article/qa-old-article","[data-save-article]");p.locator("[data-save-article]").click();text(p,"[data-save-article]","Saved");go(p,"/dashboard/saved","[data-personal-list] a[href='#/dashboard/article/qa-old-article']")
        check(label+"saved article route",saved)
        def notes():
            go(p,"/dashboard/notifications","[data-read]");text(p,"[data-personal-list]","QA notice");p.locator("[data-read]").click();p.wait_for_function("document.querySelectorAll('[data-read]').length===0");p.reload();text(p,"[data-personal-list]","Read")
        check(label+"notifications read persistence",notes)
        def deny():go(p,"/admin/overview","h1:has-text('Access denied')")
        check(label+"member admin rejection",deny)
        def logout():go(p,"/logout","[data-auth-form]");go(p,"/dashboard","[data-auth-form]")
        check(label+"logout and private redirect",logout)
        p.evaluate("localStorage.setItem('qaRole','administrator');localStorage.removeItem('qaDb');localStorage.setItem('qaSession','yes')")
        p.reload(wait_until='domcontentloaded')
        def admin():
            go(p,"/admin/overview",".ws-admin-enterprise");require(p.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"))
            if width==390:
                p.locator("[data-ws-menu]").click();require(p.locator("#ws-navigation").is_visible());p.keyboard.press("Escape")
        check(label+"admin shell and responsive menu",admin)
        def article_editor():
            go(p,"/admin/news?status=pending_review","[data-editor]");p.fill("[data-editor] [name=title]","Fixture news");p.fill("[data-editor] [name=summary]","Fixture summary");p.fill("[data-editor] [name=content]","Fixture body");p.locator("[data-editor] [type=submit]").click();text(p,"[data-message]","Saved successfully")
        check(label+"admin article editor submission contract",article_editor)
        p.evaluate("localStorage.setItem('qaRole','editor')")
        p.reload(wait_until='domcontentloaded')
        def editor_scope():
            go(p,"/admin/overview",".ws-admin-enterprise");require(p.locator("#ws-navigation a[href='#/admin/users']").count()==0);require(p.locator("#ws-navigation a[href='#/admin/news?type=broker']").count()==1);go(p,"/admin/users","h1:has-text('Access denied')")
        check(label+"staff scoped navigation and route denial",editor_scope)
        c.close()
    b.close()
print(json.dumps({"fixture_only":True,"checks":len(results),"passed":sum(x[1] for x in results),"failed":[x[0] for x in results if not x[1]]}),flush=True)
sys.exit(0 if all(x[1] for x in results) else 1)
