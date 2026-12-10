"""Focused independent populated workflow acceptance, disposable stack only."""
import os, subprocess, re, json, sys
from urllib.request import Request, urlopen
from playwright.sync_api import sync_playwright, expect
BASE="http://localhost:3100"
AUTH="http://localhost:54321"
if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL")!=AUTH:
    raise SystemExit("Refusing member fixtures outside isolated stack")
PSQL=["psql","-h","localhost","-p","55433","-U","postgres","-d","app","-q","-v","ON_ERROR_STOP=1","-tAc"]
def sql(q):return subprocess.check_output(PSQL+[q],text=True).strip()
def ok(msg):print("PASS "+msg,flush=True)
def login(page,email,password):
    page.goto(BASE+"/login")
    page.fill("#email",email)
    page.fill("input[name=password]",password)
    page.get_by_role("button",name="Login",exact=True).click()
    page.wait_for_url("**/dashboard",timeout=15000)
def consent(page):
    button=page.get_by_role("button",name="Essential only",exact=True)
    if button.is_visible():
        button.click()
        expect(page.get_by_role("region",name="Privacy choices")).not_to_be_visible()
def local_auth(path, payload):
    service=os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    request=Request(AUTH+"/auth/v1"+path,data=json.dumps(payload).encode(),headers={"Content-Type":"application/json","apikey":service,"Authorization":"Bearer "+service})
    # Do not print token, link, response headers, or request body.
    with urlopen(request,timeout=10) as resp:return json.load(resp)
def run_ib(browser):
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"],viewport={"width":1440,"height":900})
    admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900})
    guest=browser.new_context()
    p,a,g=member.new_page(),admin.new_page(),guest.new_page()
    uid=sql("select id from profiles where email='desktop-member@test.local'")
    assert uid
    try:
        sql("insert into brokers(slug,name,is_sample) values ('ib-acceptance-fixture','IB Acceptance Fixture',false);")
        bid=sql("select id from brokers where slug='ib-acceptance-fixture'")
        sql(f"insert into ib_programs(broker_id,program_kind,title,description,official_url,commission_basis,active) values ('{bid}','ib','IB Workflow Fixture','Isolated synthetic program only','https://example.invalid/fixture','volume',true),('{bid}','affiliate','Affiliate Workflow Fixture','Isolated synthetic program only','https://example.invalid/fixture2','cpa',true);")
        program=sql("select id from ib_programs where title='IB Workflow Fixture'")
        g.goto(BASE+"/ib-programs?q=Workflow%20Fixture");consent(g)
        expect(g.get_by_role("heading",name="IB Workflow Fixture",exact=True)).to_be_visible()
        expect(g.get_by_role("heading",name="Affiliate Workflow Fixture",exact=True)).to_be_visible()
        g.locator("input[name=compare]").first.check();g.locator("input[name=compare]").last.check()
        g.get_by_role("button",name="Compare",exact=True).click()
        expect(g.get_by_role("heading",name="Program comparison")).to_be_visible()
        expect(g.get_by_role("table")).to_contain_text("IB Workflow Fixture")
        expect(g.get_by_role("table")).to_contain_text("Affiliate Workflow Fixture")
        ok("IB programs comparison with two real isolated DB rows")
        p.goto(BASE+"/dashboard/ib");consent(p)
        profile=p.get_by_role("region",name="IB directory profile")
        profile.get_by_label("Display name").fill("Private IB Workflow Fixture")
        profile.get_by_label("Region").fill("Fixture region")
        profile.get_by_label("Bio").fill("Disposable public profile, no contact details.")
        profile.get_by_label("I consent to publication",exact=False).check()
        profile.get_by_role("button",name="Submit for review").click()
        expect(profile.get_by_text("Status: pending")).to_be_visible()
        assert sql(f"select status from ib_directory_profiles where user_id='{uid}'")=="pending"
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture")).to_have_count(0)
        assert p.request.get(BASE+"/admin/ib").status==404
        ok("IB pending profile not publicly visible; ordinary member cannot moderate")
        evidence=p.get_by_role("region",name="Private verification evidence")
        evidence.get_by_label("Official source URL").fill("https://example.invalid/isolated-ib-evidence")
        evidence.get_by_label("Evidence explanation").fill("Synthetic isolated evidence, not real verification.")
        evidence.get_by_role("button",name="Submit private evidence").click()
        expect(evidence.get_by_text("Evidence status: pending")).to_be_visible()
        # Isolated direct database-role checks: application checks alone are insufficient.
        sql("begin; set local role anon; do $privacy$ begin perform 1 from public.ib_verification_evidence; raise exception 'Anonymous evidence read succeeded'; exception when insufficient_privilege then null; end; $privacy$; rollback;")
        sql(f"begin; set local role authenticated; select set_config('request.jwt.claim.sub','{uid}',true); do $privacy$ begin update public.ib_verification_evidence set status='verified',reviewed_at=now(),reviewed_by='{uid}',review_note='Unauthorized fixture self review' where user_id='{uid}'; raise exception 'Member self-verification succeeded'; exception when insufficient_privilege then null; end; $privacy$; rollback;")
        assert sql(f"select status from ib_verification_evidence where user_id='{uid}'")=="pending"
        # Distinct synthetic JWT subject cannot read another applicant's evidence.
        rows=sql(f"begin; set local role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000009',true); select count(*) from public.ib_verification_evidence where user_id='{uid}'; rollback;").splitlines()
        assert rows[-1]=="0","Another member could read private evidence"
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_text("Synthetic isolated evidence",exact=False)).to_have_count(0)
        a.goto(BASE+"/admin/ib")
        ecard=a.locator("article").filter(has_text="Synthetic isolated evidence")
        ecard.get_by_label("Evidence decision").select_option("rejected")
        ecard.get_by_label("Private review rationale").fill("Fixture rejection: no genuine source supplied.")
        ecard.get_by_role("button",name="Save evidence decision").click()
        expect(a.get_by_role("status")).to_have_text("Evidence rejected.")
        assert sql(f"select status from ib_verification_evidence where user_id='{uid}'")=="rejected", "Evidence transaction did not persist rejected"
        assert sql(f"select count(*) from ib_verification_evidence where user_id='{uid}' and reviewed_at is not null and reviewed_by is not null and length(review_note)>=20")=="1"
        p.goto(BASE+"/dashboard/ib")
        expect(evidence.get_by_text("Evidence status: rejected")).to_be_visible()
        evidence.get_by_label("Evidence explanation").fill("Synthetic resubmission for isolated lifecycle testing.")
        evidence.get_by_role("button",name="Submit private evidence").click()
        expect(evidence.get_by_text("Evidence status: pending")).to_be_visible()
        a.goto(BASE+"/admin/ib")
        ecard=a.locator("article").filter(has_text="Synthetic resubmission")
        ecard.get_by_label("Evidence decision").select_option("verified")
        ecard.get_by_label("Private review rationale").fill("Isolated fixture decision only, not a real authorization.")
        ecard.get_by_role("button",name="Save evidence decision").click()
        expect(a.get_by_role("status")).to_have_text("Evidence verified.")
        assert sql(f"select status from ib_verification_evidence where user_id='{uid}'")=="verified", "Evidence transaction did not persist verified"
        assert sql(f"select count(*) from ib_verification_evidence where user_id='{uid}' and reviewed_at is not null and reviewed_by is not null and length(review_note)>=20")=="1"
        p.goto(BASE+"/dashboard/ib")
        expect(evidence.get_by_text("Evidence status: verified",exact=True)).to_be_visible()
        ecard=a.locator("article").filter(has_text="Synthetic resubmission")
        expect(ecard.get_by_role("heading")).to_contain_text("· verified")
        ecard.get_by_label("Evidence decision").select_option("revoked")
        ecard.get_by_label("Private review rationale").fill("Isolated fixture revocation of internal evidence decision.")
        ecard.get_by_role("button",name="Save evidence decision").click()
        expect(a.get_by_role("status")).to_have_text("Evidence revoked.")
        assert sql(f"select status from ib_verification_evidence where user_id='{uid}'")=="revoked", "Evidence transaction did not persist revoked"
        assert sql(f"select count(*) from ib_verification_evidence where user_id='{uid}' and reviewed_at is not null and reviewed_by is not null and length(review_note)>=20")=="1"
        p.goto(BASE+"/dashboard/ib")
        expect(evidence.get_by_text("Evidence status: revoked",exact=True)).to_be_visible()
        expect(evidence.get_by_text("Isolated fixture revocation of internal evidence decision.",exact=True)).to_be_visible()
        p.reload()
        expect(evidence.get_by_text("Evidence status: revoked",exact=True)).to_be_visible()
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_text("Synthetic resubmission",exact=False)).to_have_count(0)
        ok("IB private evidence submission, rejection, resubmission, internal review and revocation")
        request=p.get_by_role("region",name="Partnership enquiry")
        field=request.get_by_label("Program",exact=True)
        expect(field).to_have_count(1)
        expect(field.locator("option",has_text="IB Workflow Fixture")).to_have_count(1)
        field.select_option(program)
        expect(field).to_have_value(program)
        request.get_by_label("Message").fill("Private fixture partnership enquiry")
        request.get_by_role("button",name="Submit private enquiry").click()
        expect(p.get_by_role("status")).to_contain_text("Private request submitted")
        assert sql(f"select count(*) from ib_partnership_requests where user_id='{uid}' and program_id='{program}' and status='pending'")=="1"
        a.goto(BASE+"/admin/ib")
        card=a.locator("article").filter(has_text="Private IB Workflow Fixture").filter(has=a.get_by_label("Moderation decision"))
        card.get_by_label("Moderation decision").select_option("approved")
        card.get_by_role("button",name="Save",exact=True).click()
        expect(a.get_by_role("status")).to_contain_text("Moderation saved")
        assert sql(f"select status from ib_directory_profiles where user_id='{uid}'")=="approved"
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture")).to_be_visible()
        expect(g.get_by_text("Private fixture partnership enquiry",exact=True)).to_have_count(0)
        g.goto(BASE+"/ib-programs")
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture",exact=True)).to_be_visible()
        expect(g.get_by_text("Private fixture partnership enquiry",exact=True)).to_have_count(0)
        g.goto(BASE+"/ib-directory")
        # Approved display fields may be public; private identifiers and evidence are not.
        sql("begin;set local role anon;do $privacy$ begin perform user_id from public.ib_directory_profiles;raise exception 'Anonymous private identifier read succeeded';exception when insufficient_privilege then null;end; $privacy$; rollback;")
        rows=sql(f"begin;set local role authenticated;select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000009',true);select count(*) from public.ib_directory_profiles where user_id='{uid}';rollback;").splitlines()
        assert rows[-1]=="0","Another signed-in subject could read approved applicant identifiers"
        p.goto(BASE+"/ib-directory")
        expect(p.get_by_role("heading",name="Private IB Workflow Fixture")).to_be_visible()
        g.get_by_label("IB region").select_option("Fixture region")
        g.get_by_role("button",name="Search",exact=True).last.click()
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture")).to_be_visible()
        g.get_by_label("Search IB directory").fill("unmatched-mobile-fixture")
        g.get_by_role("button",name="Search",exact=True).last.click()
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture")).to_have_count(0)
        expect(g.get_by_text("No matching approved listings",exact=True)).to_be_visible()
        ok("Approved public fields remain visible; private identifiers denied, public IB region/search filtering")
        # A second, explicitly consented review exercises the public projection.
        # This uses a synthetic applicant and an official URL string in a
        # disposable local stack; no genuine authorization is asserted.
        p.goto(BASE+"/dashboard/ib")
        evidence.get_by_label("Official source URL").fill("https://www.cysec.gov.cy/en-GB/home/")
        evidence.get_by_label("Evidence explanation").fill("Disposable applicant, synthetic review workflow only.")
        evidence.get_by_label("If approved, I consent",exact=False).check()
        evidence.get_by_role("button",name="Submit private evidence").click()
        expect(evidence.get_by_text("Evidence status: pending",exact=True)).to_be_visible()
        a.goto(BASE+"/admin/ib")
        ecard=a.locator("article").filter(has_text="Disposable applicant, synthetic review workflow only.")
        ecard.get_by_label("Evidence decision").select_option("verified")
        ecard.get_by_label("Private review rationale").fill("Synthetic isolated decision; no real applicant authorization asserted.")
        ecard.get_by_label("I independently checked",exact=False).check()
        ecard.get_by_role("button",name="Save evidence decision").click()
        expect(a.get_by_role("status")).to_have_text("Evidence verified.")
        assert sql(f"select public_review_confirmed::text from ib_verification_evidence where user_id='{uid}'")=="true"
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_text("Official evidence reviewed by FX staff",exact=False)).to_be_visible()
        expect(g.get_by_text("Disposable applicant, synthetic review workflow only.",exact=True)).to_have_count(0)
        expect(g.get_by_text("https://www.cysec.gov.cy/en-GB/home/",exact=True)).to_have_count(0)
        # Stale evidence cannot retain the public status.
        # Assert the stale-date constraint at the read boundary without
        # bypassing the immutable review transition. A direct repeat review
        # must be refused, and the displayed status persists.
        sql(f"begin; do $stale$ begin update public.ib_verification_evidence set reviewed_at=now()-interval '181 days' where user_id='{uid}'; raise exception 'Repeat review unexpectedly allowed'; exception when raise_exception then if sqlerrm<>'Invalid evidence review transition' then raise; end if; end; $stale$; rollback;")
        g.reload()
        expect(g.get_by_text("Official evidence reviewed by FX staff",exact=False)).to_be_visible()
        a.goto(BASE+"/admin/ib")
        ecard=a.locator("article").filter(has_text="Disposable applicant, synthetic review workflow only.")
        ecard.get_by_label("Evidence decision").select_option("revoked")
        ecard.get_by_label("Private review rationale").fill("Synthetic isolated review revoked after test.")
        ecard.get_by_role("button",name="Save evidence decision").click()
        expect(a.get_by_role("status")).to_have_text("Evidence revoked.")
        g.reload()
        expect(g.get_by_text("Official evidence reviewed by FX staff",exact=False)).to_have_count(0)
        ok("Consent-gated public evidence review, immutable and revoked status; no private fields")
        # Separate historical fixture in a single rolled-back transaction.
        # No trigger is disabled and no existing review is rewritten.
        sql(f"""begin;
        insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role)
        values ('10000000-0000-4000-8000-000000000019','expired-ib-fixture@test.local',now(),'{{"full_name":"Expired IB Fixture"}}'::jsonb,'{{}}'::jsonb,now(),now(),'authenticated','authenticated');
        insert into public.ib_directory_profiles(user_id,display_name,region,bio,status)
        values ('10000000-0000-4000-8000-000000000019','Expired IB Fixture','Fixture region','Historical synthetic review','approved');
        insert into public.ib_verification_evidence(user_id,source_url,evidence_note,status,publish_review_status,public_review_confirmed,submitted_at,reviewed_at,reviewed_by,review_note)
        values ('10000000-0000-4000-8000-000000000019','https://www.cysec.gov.cy/en-GB/home/','Historical synthetic official-source fixture','verified',true,true,now()-interval '182 days',now()-interval '181 days','{uid}','Synthetic historic staff review, not a real identity');
        set local role anon;
        do $expiry$ begin
         if (select reviewed_evidence from public.ib_directory_public where display_name='Expired IB Fixture') is distinct from false then raise exception 'Expired review still public';end if;
        end $expiry$;
        reset role;
        rollback;""")
        ok("Expired public evidence review suppressed by actual anonymous database read")
        card=a.locator("article").filter(has_text="Private fixture partnership enquiry")
        card.get_by_label("Moderation decision").select_option("reviewed")
        card.get_by_role("button",name="Save",exact=True).click()
        expect(a.get_by_role("status")).to_contain_text("Moderation saved")
        p.goto(BASE+"/dashboard/ib")
        expect(p.get_by_text("IB Workflow Fixture · reviewed",exact=False)).to_be_visible()
        assert sql(f"select status from ib_partnership_requests where user_id='{uid}' and program_id='{program}'")=="reviewed"
        enquiry_id=sql(f"select id from ib_partnership_requests where user_id='{uid}' and program_id='{program}'")
        expect(p.get_by_text("Internal reference: "+enquiry_id,exact=True)).to_be_visible()
        expect(p.get_by_text("Broker delivery not confirmed.",exact=False)).to_be_visible()
        expect(p.get_by_role("link",name="Open official program details")).to_have_count(0)
        expect(p.get_by_text("Official program link unavailable.",exact=True)).to_be_visible()
        p.get_by_role("button",name="Remove my listing").click()
        expect(p.get_by_role("status")).to_contain_text("Directory profile removed")
        g.goto(BASE+"/ib-directory")
        expect(g.get_by_role("heading",name="Private IB Workflow Fixture")).to_have_count(0)
        ok("IB enquiry lifecycle, moderation, approved publication and listing removal")
    finally:
        sql(f"delete from ib_partnership_requests where user_id='{uid}';delete from ib_directory_profiles where user_id='{uid}';delete from brokers where slug='ib-acceptance-fixture';")
        for ctx in [member,admin,guest]:ctx.close()
def run_recovery(browser):
    # A real, separate disposable user. GoTrue admin generates a one-use recovery token,
    # rather than requiring an external SMTP inbox. This does NOT prove email delivery.
    email="recovery-fixture@test.local"
    old="RecoveryFixture123"
    new="RecoveryFixture456"
    context=browser.new_context(viewport={"width":1440,"height":900})
    p=context.new_page()
    try:
        p.goto(BASE+"/signup")
        p.fill("#full_name","Recovery Fixture")
        p.fill("#email",email)
        p.select_option("#country","AE")
        p.select_option("#profession","other")
        p.fill("#phone","501234567")
        p.fill("input[name=password]",old)
        p.fill("input[name=confirm_password]",old)
        p.check("input[name=terms]")
        p.get_by_role("button",name="Create Account").click()
        p.wait_for_url("**/dashboard",timeout=15000)
        assert sql(f"select (email_verified_at is not null)::text from profiles where email='{email}'")=="true"
        context.close()
        context=browser.new_context(viewport={"width":1440,"height":900})
        p=context.new_page()
        p.goto(BASE+"/forgot-password")
        p.get_by_label("Email",exact=True).fill(email)
        p.get_by_role("button",name="Send reset link").click()
        expect(p.get_by_text("If an account exists for that email",exact=False)).to_be_visible()
        data=local_auth("/admin/generate_link",{"type":"recovery","email":email})
        token=data.get("hashed_token") or data.get("properties",{}).get("hashed_token")
        assert token,"Isolated Auth did not return a recovery hash"
        try:
            response=context.request.get(BASE+"/auth/confirm",params={"token_hash":token,"type":"recovery","next":"/reset-password"},max_redirects=0)
            assert response.status in (302,303,307,308) and response.headers.get("location","").endswith("/reset-password"),"Recovery confirmation failed"
        except Exception:
            raise AssertionError("Disposable recovery confirmation did not establish a reset session") from None
        p.goto(BASE+"/reset-password")
        p.fill("input[name=password]",new)
        p.fill("input[name=confirm_password]",new)
        p.get_by_role("button",name="Update password").click()
        expect(p.get_by_text("Password updated.",exact=False)).to_be_visible()
        context.close()
        context=browser.new_context(viewport={"width":1440,"height":900})
        p=context.new_page()
        login(p,email,new)
        ok("real GoTrue recovery token, reset UI and subsequent new-password login")
        # Old password must no longer authenticate (never log response bodies or token).
        rejected=context.request.post(AUTH+"/auth/v1/token?grant_type=password",headers={"apikey":os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]},data={"email":email,"password":old})
        assert rejected.status in (400,401,422)
        ok("old password rejected after recovery")
    finally:
        context.close()
        sql(f"delete from auth.users where email='{email}';")
def run_access(browser):
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"],viewport={"width":1440,"height":900})
    guest=browser.new_context()
    p=member.new_page();uid=sql("select id from profiles where email='desktop-member@test.local'")
    assert uid
    # Use the explicit non-sample, already-published isolated fixture. A random UUID
    # order can select a sample article that the production-mode policy must reject.
    article=sql("select id from news_articles where slug='launch-isolated-article' and status='published' and not is_sample and published_at<=now()")
    assert article, "Published non-sample acceptance fixture missing"
    assert article
    keys=("banner_prompts","video_scripts","ai_studio","saved_content","notifications")
    try:
        assert guest.request.get(BASE+"/dashboard/saved",max_redirects=0).status in (302,303,307,308)
        assert guest.request.get(BASE+"/api/ai/sources").status==401
        p.goto(BASE+"/dashboard/prompts")
        expect(p.get_by_role("button",name="Copy Prompt").first).to_be_visible()
        for key in keys:
            sql(f"insert into user_feature_access(user_id,feature_key,enabled) values ('{uid}','{key}',false) on conflict(user_id,feature_key) do update set enabled=false")
        for route in ("prompts","scripts","studio","saved","notifications"):
            assert member.request.get(BASE+"/dashboard/"+route).status==404,route
        p.goto(BASE+"/free-tools/banner-prompts")
        expect(p.get_by_role("button",name="Copy Prompt")).to_have_count(0)
        assert member.request.get(BASE+"/api/ai/sources").status==403
        assert member.request.get(BASE+"/api/ai/sources?admin_studio=1").status==403
        assert member.request.post(BASE+"/api/saved",headers={"Origin":BASE},data={"content_type":"article","content_id":article}).status==403
        assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0"
        p.goto(BASE+"/dashboard")
        for route in ("saved","notifications"):
            expect(p.locator(f".fx-terminal-top-links a[href='/dashboard/{route}']")).to_have_count(0)
        # Direct authenticated PostgreSQL role, separate from application routes. Verify
        # positive owner identity and fail-closed data policies without service-role reads.
        rows=sql(f"begin; set local role authenticated; select set_config('request.jwt.claim.sub','{uid}',true); select count(*) from banner_prompts where access_level='members'; select public.member_feature_allowed('saved_content'); rollback;").splitlines()
        assert rows==[uid,"0","f"],"Disabled member received full creator rows or enabled feature"
        sql(f"begin; set local role authenticated; select set_config('request.jwt.claim.sub','{uid}',true); do $policy_test$ begin insert into saved_content(user_id,content_type,content_id,title) values ('{uid}','article','{article}','Denied fixture'); raise exception 'Disabled save unexpectedly accepted'; exception when insufficient_privilege then null; end; $policy_test$; rollback;")
        assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0"
        ok("guest/member permissions and disabled feature routes, source picker, saved mutation and public preview")
    finally:
        sql(f"delete from user_feature_access where user_id='{uid}' and feature_key in ('banner_prompts','video_scripts','ai_studio','saved_content','notifications')")
        member.close();guest.close()
def run_admin_operations(browser):
    admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900})
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"],viewport={"width":1440,"height":900})
    guest=browser.new_context()
    a,p=admin.new_page(),member.new_page()
    uid=sql("select id from profiles where email='desktop-member@test.local'")
    aid=sql("select id from profiles where email='desktop-admin@test.local'")
    try:
        a.goto(BASE+"/admin/users/"+uid);consent(a)
        a.get_by_label("Editor",exact=True).check()
        a.once("dialog",lambda d:d.accept())
        a.get_by_role("button",name="Save roles",exact=True).click()
        expect(a.get_by_role("status").filter(has_text="Roles updated.")).to_be_visible()
        assert sql(f"select string_agg(role_key,',' order by role_key) from user_roles where user_id='{uid}'")=="editor,member"
        assert member.request.get(BASE+"/admin/r/brokers").status==200
        assert member.request.get(BASE+"/admin/users").status==404
        assert member.request.get(BASE+"/admin/jobs").status==404
        sql(f"begin;set local role authenticated;select set_config('request.jwt.claim.sub','{uid}',true);do $denied$ begin perform public.replace_member_roles('{uid}',array['super_admin']);raise exception 'Unauthorized role replacement succeeded';exception when insufficient_privilege then null;end; $denied$;rollback;")
        assert sql(f"select string_agg(role_key,',' order by role_key) from user_roles where user_id='{uid}'")=="editor,member"
        sql(f"begin;set local role authenticated;select set_config('request.jwt.claim.sub','{aid}',true);do $denied$ begin perform public.replace_member_roles('{aid}',array['member']);raise exception 'Own Super Admin removal succeeded';exception when insufficient_privilege then null;end; $denied$;rollback;")
        a.reload()
        a.get_by_label("Editor",exact=True).uncheck()
        a.once("dialog",lambda d:d.accept())
        a.get_by_role("button",name="Save roles",exact=True).click()
        expect(a.get_by_role("status").filter(has_text="Roles updated.")).to_be_visible()
        assert sql(f"select string_agg(role_key,',' order by role_key) from user_roles where user_id='{uid}'")=="member"
        assert member.request.get(BASE+"/admin/r/brokers").status==404
        ok("Super Admin role assignment/revocation, editor allowed broker scope, denied unrelated modules and direct escalation/self-removal")
        a.get_by_label("AI limit",exact=True).fill("7")
        a.locator("div").filter(has=a.get_by_label("AI limit",exact=True)).filter(has=a.get_by_role("button",name="Save",exact=True)).last.get_by_role("button",name="Save",exact=True).click()
        expect(a.get_by_role("status").filter(has_text="AI limit saved.")).to_be_visible()
        assert sql(f"select ai_daily_limit from profiles where id='{uid}'")=="7"
        a.get_by_label("saved content",exact=True).uncheck()
        expect(a.get_by_role("status").filter(has_text="Feature access saved.")).to_be_visible()
        assert member.request.get(BASE+"/dashboard/saved").status==404
        a.get_by_label("saved content",exact=True).check()
        expect(a.get_by_role("status").filter(has_text="Feature access saved.")).to_be_visible()
        assert member.request.get(BASE+"/dashboard/saved").status==200
        a.get_by_label("Note",exact=True).fill("Isolated admin support note")
        a.get_by_role("button",name="Add note",exact=True).click()
        expect(a.get_by_text("Isolated admin support note",exact=True)).to_be_visible()
        assert sql(f"select count(*) from admin_notes where user_id='{uid}' and note='Isolated admin support note'")=="1"
        ok("Admin member limit, feature access and private note persisted through actual UI")
        a.goto(BASE+"/admin/r/brokers/new")
        a.fill("#f-name","Admin Broker Lifecycle Fixture")
        a.fill("#f-slug","admin-broker-lifecycle-fixture")
        a.fill("#f-short_description","Isolated synthetic record for administration only.")
        a.select_option("#f-status","active")
        expect(a.locator("#f-name")).to_have_value("Admin Broker Lifecycle Fixture")
        expect(a.locator("#f-status")).to_have_value("active")
        invalid=a.locator("form").filter(has=a.locator("#f-name")).evaluate("(form)=>Array.from(form.elements).filter(e=>e.validity&&!e.validity.valid).map(e=>({id:e.id,message:e.validationMessage}))")
        assert not invalid,invalid
        a.get_by_role("button",name="Save",exact=True).click()
        try:
            expect(a.get_by_text("Created successfully.",exact=True)).to_be_visible()
        except Exception:
            print("BROKER SAVE DIAGNOSTIC",a.url,a.get_by_role("alert").all_inner_texts(),a.locator("[aria-invalid=true]").evaluate_all("els=>els.map(e=>e.id)"),flush=True)
            raise
        assert "saved=1" in a.url
        bid=sql("select id from brokers where slug='admin-broker-lifecycle-fixture'")
        assert bid
        assert guest.request.get(BASE+"/brokers/admin-broker-lifecycle-fixture").status==200
        a.fill("#f-short_description","Updated isolated broker fixture.")
        a.select_option("#f-status","archived")
        a.get_by_role("button",name="Save",exact=True).click()
        expect(a.get_by_text("Saved.",exact=True)).to_be_visible()
        assert sql(f"select status from brokers where id='{bid}'")=="archived"
        assert guest.request.get(BASE+"/brokers/admin-broker-lifecycle-fixture").status==404
        ok("Admin broker creation, editing, archive and public visibility")
    finally:
        sql(f"delete from user_roles where user_id='{uid}' and role_key<>'member';delete from user_feature_access where user_id='{uid}' and feature_key='saved_content';update profiles set ai_daily_limit=null where id='{uid}';delete from admin_notes where user_id='{uid}' and note='Isolated admin support note';delete from brokers where slug='admin-broker-lifecycle-fixture';")
        admin.close();member.close();guest.close()
def run_api_security(browser):
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
    uid=sql("select id from profiles where email='desktop-member@test.local'")
    # Use the explicit non-sample, already-published isolated fixture. A random UUID
    # order can select a sample article that the production-mode policy must reject.
    article=sql("select id from news_articles where slug='launch-isolated-article' and status='published' and not is_sample and published_at<=now()")
    assert article, "Published non-sample acceptance fixture missing"
    def require_status(response,expected,label):
        assert response.status==expected, f"{label}: expected {expected}, got {response.status}"
    try:
        path=BASE+"/api/saved"
        body={"content_type":"article","content_id":article}
        require_status(member.request.post(path,headers={"Origin":"https://foreign.invalid"},data=body),403,"foreign origin")
        require_status(member.request.post(path,headers={"Origin":"https://localhost:3100"},data=body),403,"wrong protocol")
        require_status(member.request.post(path,headers={"Origin":BASE},data={"content_type":"invalid","content_id":article}),400,"invalid content type")
        require_status(member.request.post(path,headers={"Origin":BASE},data={**body,"title":"é"*1500}),400,"UTF8 body size")
        assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0","Unexpected saved-content row"
        # Deterministic shared DB quota: consume the actual 60-request window in the
        # disposable DB, then verify the real app returns 429 (not a mock limiter).
        sql(f"delete from rate_limits where key='saved:{uid}'; select public.rate_limit_hit('saved:{uid}',60,60) from generate_series(1,60);")
        response=member.request.post(path,headers={"Origin":BASE},data=body)
        if response.status!=429:
            # A UTC minute boundary may have reset the fixed window; refill once.
            sql(f"select public.rate_limit_hit('saved:{uid}',60,60) from generate_series(1,60);")
            response=member.request.post(path,headers={"Origin":BASE},data=body)
        require_status(response,429,"shared database quota")
        assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0","Unexpected saved-content row"
        sql(f"delete from rate_limits where key='saved:{uid}'")
        require_status(member.request.post(path,headers={"Origin":BASE},data=body),200,"save after quota reset")
        require_status(member.request.delete(path,headers={"Origin":BASE},data=body),200,"delete after quota reset")
        assert sql(f"select count(*) from saved_content where user_id='{uid}'")=="0","Unexpected saved-content row"
        assert sql("select has_function_privilege('authenticated','public.rate_limit_hit(text,int,int)','execute')")=="f","Authenticated quota RPC exposure"
        assert sql("select has_function_privilege('anon','public.rate_limit_hit(text,int,int)','execute')")=="f","Anonymous quota RPC exposure"
        ok("actual API cross-origin/input/UTF8 size rejection, shared database rate limit and recovery, private quota RPC")
    finally:
        sql(f"delete from rate_limits where key='saved:{uid}'; delete from saved_content where user_id='{uid}'")
        member.close()
def run_jobs_failure(browser):
    admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900})
    a=admin.new_page()
    try:
        # Private-address source is intentionally refused before any network access.
        sql("insert into news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,trusted,auto_publish,priority,refresh_minutes,next_run_at) values ('Blocked Source Acceptance Fixture','https://127.0.0.1/fixture','financial_rss','trading',true,true,false,false,100,15,now()-interval '1 minute')")
        sid=sql("select id from news_sources where name='Blocked Source Acceptance Fixture'")
        # All existing seeded sources remain disabled; do not contact external systems.
        assert sql(f"select count(*) from news_sources where id<>'{sid}' and enabled and collection_permitted and next_run_at<=now()")=="0"
        a.goto(BASE+"/admin/jobs");consent(a)
        a.get_by_role("button",name="Refresh all due sources",exact=True).click()
        expect(a.get_by_role("status").filter(has_text="sources failed")).to_be_visible()
        assert sql(f"select status from news_source_runs where source_id='{sid}' order by started_at desc limit 1")=="failed"
        assert sql(f"select count(*) from news_source_errors where source_id='{sid}'")=="1"
        assert sql(f"select (consecutive_failures=1 and locked_until is null and next_run_at>now())::text from news_sources where id='{sid}'")=="true"
        assert sql("select last_status from scheduled_jobs where key='news_refresh'")=="failed"
        a.reload()
        expect(a.get_by_text("Blocked Source Acceptance Fixture",exact=True)).to_be_visible()
        expect(a.get_by_text("1 failures (backing off)",exact=True)).to_be_visible()
        assert sql("select count(*) from job_execution_logs where job_key='news_refresh' and status='failed'")!="0"
        ok("Real manual source refresh SSRF rejection, recorded source/job failure, backoff and admin monitoring")
    finally:
        sql("delete from news_sources where name='Blocked Source Acceptance Fixture'")
        admin.close()
def run_preferences(browser):
    member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"],viewport={"width":1440,"height":900})
    p=member.new_page();uid=sql("select id from profiles where email='desktop-member@test.local'")
    old=sql(f"select market_categories::text from user_preferences where user_id='{uid}'")
    try:
        sql("insert into news_articles(slug,title,news_type,status,market,priority,is_sample,published_at) values ('personal-gold-fixture','Personal Gold Workflow Fixture','trading','published','gold','warm',false,now()),('personal-forex-fixture','Personal Forex Workflow Fixture','trading','published','forex','warm',false,now());")
        p.goto(BASE+"/dashboard/settings");consent(p)
        prefs=p.locator("#preferences")
        for box in prefs.locator("input[name=markets]").all():box.uncheck()
        prefs.locator("input[name=markets][value=gold]").check()
        prefs.get_by_role("button",name="Save",exact=True).click()
        expect(prefs.get_by_role("status")).to_contain_text("Preferences saved")
        p.goto(BASE+"/dashboard")
        section=p.get_by_role("region",name="Personalized news")
        expect(section.get_by_text("Gold",exact=True)).to_be_visible()
        expect(section.get_by_role("link",name="Personal Gold Workflow Fixture")).to_be_visible()
        expect(section.get_by_role("link",name="Personal Forex Workflow Fixture")).to_have_count(0)
        ok("saved market preference actually changes desktop personalized news")
    finally:
        sql("delete from news_articles where slug in ('personal-gold-fixture','personal-forex-fixture');")
        if old:sql(f"update user_preferences set market_categories='{old}'::text[] where user_id='{uid}'")
        member.close()
with sync_playwright() as p:
    browser=p.chromium.launch()
    failures=[]
    for name,fn in [("IB lifecycle",run_ib),("Account recovery",run_recovery),("Personalized dashboard",run_preferences),("Member feature permissions",run_access),("Admin operations and roles",run_admin_operations),("API security and rate limits",run_api_security),("Job failure monitoring",run_jobs_failure)]:
        try:fn(browser)
        except Exception as exc:
            # Auth tokens never printed by recovery diagnostics.
            message="See isolated browser/auth failure" if name=="Account recovery" else str(exc)[:1800]
            print("FAIL "+name+" "+message,flush=True);failures.append(name)
    browser.close()
    if failures:raise SystemExit("Focused failures: "+", ".join(failures))
