"""Real signup -> delivered SMTP message -> one-use confirmation -> login.
All messages and credentials are disposable and never uploaded or printed.
"""
import os,subprocess,time
from pathlib import Path
from email import policy
from email.parser import BytesParser
from html.parser import HTMLParser
from urllib.parse import urlparse,parse_qs
from playwright.sync_api import sync_playwright,expect

BASE="http://localhost:3100"
AUTH="http://localhost:54321"
EMAIL="email-verification-fixture@test.local"
PASSWORD="VerificationFixture123!"
if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("FX_TEST_EMAIL_VERIFICATION")!="1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL")!=AUTH:
    raise SystemExit("Refusing email fixture outside disposable stack")
ROOT=Path(os.environ["FX_EMAIL_CAPTURE_DIR"])
PSQL=["psql","-h","localhost","-p","55433","-U","postgres","-d","app","-q","-v","ON_ERROR_STOP=1","-tAc"]
def sql(q):return subprocess.check_output(PSQL+[q],text=True).strip()
def state():
    return sql("select (email_verified_at is not null)::text from profiles where email='"+EMAIL+"'")
class Links(HTMLParser):
    def __init__(self):super().__init__();self.hrefs=[]
    def handle_starttag(self,tag,attrs):
        if tag=="a":self.hrefs.extend(v for k,v in attrs if k=="href" and v)
def received(after):
    deadline=time.monotonic()+20
    while time.monotonic()<deadline:
        paths=set(ROOT.glob("*.eml"))-after
        if paths:
            if len(paths)!=1:raise AssertionError("Expected one new verification message")
            try:
                path=paths.pop()
                msg=BytesParser(policy=policy.default).parsebytes(path.read_bytes())
                assert msg["To"].addresses[0].addr_spec==EMAIL
                assert msg["From"].addresses[0].addr_spec=="fixture-sender@test.local"
                html=msg.get_body(preferencelist=("html",))
                assert html is not None
                parser=Links();parser.feed(html.get_content())
                assert len(parser.hrefs)==1
                url=urlparse(parser.hrefs[0]);qs=parse_qs(url.query,strict_parsing=True)
                assert (url.scheme,url.netloc,url.path,url.fragment)==("http","localhost:3100","/auth/confirm","")
                assert set(qs)=={"token_hash","type","next"} and qs["type"]==["email"] and qs["next"]==["/dashboard"]
                assert len(qs["token_hash"])==1 and 20<=len(qs["token_hash"][0])<=256
                return qs["token_hash"][0]
            except Exception:raise AssertionError("Malformed or misdirected disposable SMTP message") from None
        time.sleep(.2)
    raise AssertionError("Real SMTP delivery not observed")
def confirm(ctx,token,valid):
    try:
        response=ctx.request.get(BASE+"/auth/confirm",params={"token_hash":token,"type":"email","next":"/dashboard"},max_redirects=0)
        assert response.status in (302,303,307,308)
        expected="/dashboard" if valid else "/verify-email?error=invalid_link"
        assert response.headers.get("location") in (expected,BASE+expected)
    except Exception:raise AssertionError("Unexpected confirmation or replay result") from None
def login(page):
    page.goto(BASE+"/login")
    page.fill("#email",EMAIL);page.fill("input[name=password]",PASSWORD)
    page.get_by_role("button",name="Login",exact=True).click()
def main():
    assert not list(ROOT.glob("*.eml")) and state()==""
    with sync_playwright() as p:
        browser=p.chromium.launch()
        signup=browser.new_context(viewport={"width":1440,"height":900})
        anonymous=browser.new_context();confirmed=browser.new_context()
        try:
            page=signup.new_page()
            page.goto(BASE+"/signup")
            consent=page.get_by_role("button",name="Essential only",exact=True)
            if consent.is_visible():consent.click()
            page.fill("#full_name","Email Verification Fixture");page.fill("#email",EMAIL)
            page.select_option("#country","AE");page.select_option("#profession","other")
            page.fill("#phone","501234567");page.fill("input[name=password]",PASSWORD)
            page.fill("input[name=confirm_password]",PASSWORD);page.check("input[name=terms]")
            page.get_by_role("button",name="Create Account").click()
            page.wait_for_url("**/signup/success?*",timeout=20000)
            token=received(set())
            assert state()=="false"
            assert signup.request.get(BASE+"/dashboard",max_redirects=0).status in (302,303,307,308)
            login(page)
            expect(page.get_by_text("Please verify your email first.",exact=False)).to_be_visible()
            print("PASS real registration and SMTP message; unverified account cannot log in",flush=True)
            first=set(ROOT.glob("*.eml"));time.sleep(2)
            page.goto(BASE+"/verify-email")
            page.get_by_label("Email",exact=True).fill(EMAIL)
            page.get_by_role("button",name="Resend verification email",exact=True).click()
            expect(page.get_by_text("If this email is awaiting verification",exact=False)).to_be_visible()
            replacement=received(first)
            assert replacement!=token and state()=="false"
            confirm(anonymous,"not-a-real-token",False);confirm(anonymous,token,False)
            assert state()=="false"
            confirm(confirmed,replacement,True)
            assert state()=="true"
            confirmed_page=confirmed.new_page();confirmed_page.goto(BASE+"/dashboard")
            assert urlparse(confirmed_page.url).path=="/dashboard"
            confirm(anonymous,replacement,False)
            assert anonymous.request.get(BASE+"/dashboard",max_redirects=0).status in (302,303,307,308)
            login(anonymous.new_page());anonymous.pages[-1].wait_for_url("**/dashboard",timeout=15000)
            print("PASS actual resend delivery, stale/invalid/replayed token rejection, profile sync and new login",flush=True)
        finally:
            for ctx in (signup,anonymous,confirmed):ctx.close()
            browser.close()
            for path in ROOT.glob("*.eml"):path.unlink()
if __name__=="__main__":main()
