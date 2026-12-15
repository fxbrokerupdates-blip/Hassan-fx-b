import subprocess, os, json, threading, time
# Disposable GitHub service only. No production credentials or network database.
env=dict(os.environ,PGHOST='127.0.0.1',PGPORT='5432',PGUSER='postgres',PGPASSWORD='fixture-only',PGDATABASE='fixture')
def cmd(sql=None,file=None,check=True):
    args=['psql','-X','-qAt','-v','ON_ERROR_STOP=1']
    args+=['-f',file] if file else ['-c',sql]
    r=subprocess.run(args,env=env,text=True,capture_output=True,timeout=25)
    if check and r.returncode: raise RuntimeError(r.stderr)
    return r
def q(s): return cmd(s).stdout.strip()
q("""CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE TABLE public.brokers(id uuid PRIMARY KEY, slug text UNIQUE NOT NULL, status text NOT NULL, updated_at timestamptz NOT NULL, editorial_review text, last_verified_at timestamptz);
CREATE TABLE public.broker_profile_sources(broker_id uuid REFERENCES public.brokers(id),label text NOT NULL,url text NOT NULL,source_kind text NOT NULL,checked_at timestamptz NOT NULL,PRIMARY KEY(broker_id,url));
CREATE TABLE public.broker_promotions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),broker_id uuid REFERENCES public.brokers(id),title text NOT NULL,description text,terms_url text,source_url text,starts_at timestamptz,ends_at timestamptz,is_verified boolean NOT NULL DEFAULT false,status text NOT NULL DEFAULT 'draft');
CREATE FUNCTION public.has_permission(text) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT false';
ALTER TABLE public.brokers ENABLE ROW LEVEL SECURITY; ALTER TABLE public.broker_profile_sources ENABLE ROW LEVEL SECURITY; ALTER TABLE public.broker_promotions ENABLE ROW LEVEL SECURITY;
CREATE POLICY legacy_promo_read ON public.broker_promotions FOR SELECT TO anon,authenticated USING(status='active');
GRANT SELECT ON public.broker_promotions TO anon,authenticated;
INSERT INTO public.brokers VALUES ('00000000-0000-0000-0000-000000000001','admirals','active','2026-01-01Z','KEEP',NULL),('00000000-0000-0000-0000-000000000002','axi','archived','2026-01-01Z','KEEP_ARCHIVE',NULL);
""")
cmd(file='research/staging/broker-assignment-001e-schema-review.sql')
q("CREATE ROLE fixture_writer NOLOGIN; GRANT fx_broker_release_writer TO fixture_writer;")
def lit(x): return "'"+x.replace("'","''")+"'"
date=q("SELECT current_date::text")
fact={'kind':'fact','approved':True,'approval_reference':'SYNTHETIC','fact':{'category':'overview','field':'Fixture evidence','value':'Synthetic test only','entity':'Fixture Ltd','jurisdiction':'Fixture','source':'https://www.iana.org/domains/reserved','checkedOn':date,'status':'source_disclosure','restrictions':'Synthetic fixture only'}}
promo={'kind':'promotion','approved':True,'approval_reference':'SYNTHETIC','status':'draft','eligibility_verified':True,'entity':'Fixture Ltd','title':'Fixture campaign','description':'Synthetic test','terms_url':'https://www.iana.org/terms','source_url':'https://www.iana.org/source','eligible_regions':'GB (fixture only)','countries':['GB'],'withdrawal_conditions':'Synthetic only','checked_at':date+'T00:00:00Z','starts_at':'2025-01-01T00:00:00Z','ends_at':'2099-01-01T00:00:00Z'}
def call(slug,version,items,role='fixture_writer'):
    return f"SET ROLE {role}; SELECT fx_broker_release.import_reviewed({lit(slug)},{lit(version)},{lit(json.dumps(items))}::jsonb);"
def report(name,ok):
    if not ok: raise AssertionError(name)
    print('FX001E_TEST '+json.dumps({'name':name,'result':'PASS'}),flush=True)
def concurrent(a,b):
    # Use distinct backend sessions. A acquires row/unique-index lock and holds it.
    sa="BEGIN; "+a+" SELECT pg_sleep(1.5); COMMIT;"
    pa=subprocess.Popen(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-c',sa],env=env,text=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    # Check actual lock-holder session before issuing B.
    for _ in range(60):
        if q("SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' AND query LIKE '%pg_sleep(1.5)%'")!='0': break
        time.sleep(.05)
    else: raise AssertionError('session A did not reach lock hold')
    start=time.monotonic()
    rb=cmd(b,check=False)
    elapsed=time.monotonic()-start
    ao,ae=pa.communicate(timeout=15)
    if pa.returncode: raise RuntimeError(ae)
    return rb,elapsed,ao
version='2026-01-01T00:00:00Z'
a=call('admirals',version,[fact])
rb,elapsed,ao=concurrent(a,a)
report('two-session same-version fact import: stale second writer',rb.returncode!=0 and 'stale version' in rb.stderr and elapsed>.4 and q("SELECT jsonb_array_length(profile_facts) FROM brokers WHERE slug='admirals'")=='1')
version=q("SELECT updated_at::text FROM brokers WHERE slug='admirals'")
report('fresh-version exact fact repeat idempotent',json.loads(q(call('admirals',version,[fact])))['facts']==0)
report('editorial and profile-wide timestamp unchanged',q("SELECT editorial_review||':'||(last_verified_at IS NULL)::text FROM brokers WHERE slug='admirals'")=='KEEP:true')
fact2=json.loads(json.dumps(fact));fact2['fact']['field']='Rollback sentinel'
bad=dict(fact2,approved=False)
r=cmd(call('admirals',version,[fact2,bad]),check=False)
report('whole import rollback after later failure',r.returncode!=0 and q("SELECT jsonb_array_length(profile_facts) FROM brokers WHERE slug='admirals'")=='1')
r=cmd(call('axi','2026-01-01T00:00:00Z',[fact]),check=False)
report('archived broker rejected',r.returncode!=0 and 'archived or missing' in r.stderr)
r=cmd(call('admirals',version,[fact],role='anon'),check=False)
report('anonymous execution denied by permissions',r.returncode!=0 and 'permission denied' in r.stderr)
a=call('admirals',version,[promo])
rb,elapsed,ao=concurrent(a,a)
report('two-session promotion import serialized and deduplicated',rb.returncode==0 and json.loads(rb.stdout.strip())['draft_promotions']==0 and elapsed>.4 and q('SELECT count(*) FROM broker_promotions')=='1')
report('promotion remains draft and nonpublic',q("SELECT status||':'||public_listing_permitted::text FROM broker_promotions")=='draft:false')
# Independent writer bypasses the adapter: unique index must still prevent duplicate.
ins="INSERT INTO broker_promotions(broker_id,title,legal_entity,terms_url) VALUES ('00000000-0000-0000-0000-000000000001',' Independent ','Fixture Ltd','https://www.iana.org/independent');"
rb,elapsed,ao=concurrent(ins,ins.replace(' Independent ','independent'))
report('two independent sessions: database unique index rejects duplicate',rb.returncode!=0 and 'duplicate key' in rb.stderr and elapsed>.4 and q("SELECT count(*) FROM broker_promotions WHERE lower(btrim(title))='independent'")=='1')
q("UPDATE broker_promotions SET status='active' WHERE title='Fixture campaign'")
report('restrictive RLS defeats legacy permissive active policy',q("SET ROLE anon; SELECT count(*) FROM public.broker_promotions")=='0')
print('FX001E_ENGINE '+q('SHOW server_version'),flush=True)

# A genuine non-superuser login is needed to test SET ROLE escalation (SET ROLE from postgres cannot test it).
q("CREATE ROLE fixture_login LOGIN PASSWORD 'fixture-login-only'; GRANT fx_broker_release_writer TO fixture_login;")
def login_cmd(sql):
    e=dict(env,PGUSER='fixture_login',PGPASSWORD='fixture-login-only')
    return subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-c',sql],env=e,text=True,capture_output=True,timeout=20)
def denied(name,sql):
    r=login_cmd(sql)
    report(name,r.returncode!=0 and 'permission denied' in r.stderr)
denied('operator cannot directly overwrite structured facts',"UPDATE public.brokers SET profile_facts='[]' WHERE slug='admirals'")
denied('operator cannot directly fabricate verification timestamp',"UPDATE public.brokers SET last_verified_at=now() WHERE slug='admirals'")
denied('operator cannot directly modify archived broker',"UPDATE public.brokers SET status='active' WHERE slug='axi'")
denied('operator cannot directly insert unattributed or future source',"INSERT INTO public.broker_profile_sources VALUES ('00000000-0000-0000-0000-000000000001','fake','https://example.invalid','broker_disclosure','2099-01-01')")
denied('operator cannot directly publish unapproved promotion',"INSERT INTO public.broker_promotions(broker_id,title,status,public_listing_permitted) VALUES ('00000000-0000-0000-0000-000000000001','bypass','active',true)")
denied('operator cannot directly activate existing promotion',"UPDATE public.broker_promotions SET status='active',public_listing_permitted=true")
denied('operator cannot assume executor role',"SET ROLE fx_broker_release_executor")
denied('operator cannot replace privileged function',"CREATE OR REPLACE FUNCTION fx_broker_release.import_reviewed(text,timestamptz,jsonb) RETURNS jsonb LANGUAGE sql AS 'SELECT null::jsonb'")
r=login_cmd(call('admirals',version,[dict(fact,approved=False)],role='fx_broker_release_writer'))
report('real operator function rejects missing approval',r.returncode!=0 and 'review gate' in r.stderr)
badts=dict(fact,checked_at='2099-01-01T00:00:00Z')
r=login_cmd(call('admirals',version,[badts],role='fx_broker_release_writer'))
report('real operator function rejects future evidence time',r.returncode!=0 and 'invalid source timestamp' in r.stderr)
r=login_cmd(call('admirals',version,[dict(promo,status='active')],role='fx_broker_release_writer'))
report('real operator cannot use function to publish active promotion',r.returncode!=0 and 'promotion gate' in r.stderr)
r=login_cmd(call('admirals',version,[fact],role='fx_broker_release_writer'))
report('real operator retains valid guarded execution',r.returncode==0 and json.loads(r.stdout.strip())['facts']==0)
report('executor has no login bypass RLS or superuser',q("SELECT (NOT rolcanlogin AND NOT rolbypassrls AND NOT rolsuper)::text FROM pg_roles WHERE rolname='fx_broker_release_executor'")=='true')
report('all preserved data unchanged after bypass attempts',q("SELECT editorial_review||':'||(last_verified_at IS NULL)::text||':'||jsonb_array_length(profile_facts)::text FROM brokers WHERE slug='admirals'")=='KEEP:true:1' and q("SELECT status FROM brokers WHERE slug='axi'")=='archived')
