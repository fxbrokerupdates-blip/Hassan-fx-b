"""Create disposable browser sessions on the explicit loopback test stack only."""
import os
import subprocess
import json
import base64
import urllib.request
import urllib.error
import time
from pathlib import Path
from playwright.sync_api import sync_playwright

BASE = "http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK") != "1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL") != "http://localhost:54321":
    raise SystemExit("Refusing fixtures outside the explicit isolated local stack")
directory = Path(os.environ["FX_TEST_SESSION_DIR"])
directory.mkdir(mode=0o700, parents=True, exist_ok=True)

def sql(query):
    return subprocess.check_output(["psql", "-h", "localhost", "-p", "55433", "-U", "postgres", "-d", "app", "-v", "ON_ERROR_STOP=1", "-tAc", query], text=True).strip()

def diagnostic(email):
    # Test-only credentials; never print JWTs, raw headers, or cookie values.
    anon = os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
    def call(path, bearer, data=None):
        headers = {"apikey": anon, "Authorization": "Bearer " + bearer, "Content-Type": "application/json"}
        req = urllib.request.Request("http://localhost:54321" + path, headers=headers,
                                     data=json.dumps(data).encode() if data is not None else None)
        # Only retry loopback read diagnostics, including the read-only permissions RPC.
        # Never retry signups or other mutating requests.
        attempts = 4 if path.startswith("/rest/v1/") else 1
        for attempt in range(attempts):
            try:
                with urllib.request.urlopen(req, timeout=10) as resp:
                    return resp.status, json.load(resp)
            except urllib.error.HTTPError as err:
                status = err.code
                raw = err.read(8192)
                try:
                    body = json.loads(raw)
                except (ValueError, UnicodeError):
                    # Do not expose raw response bodies, headers or authentication data.
                    body = {"code": "NON_JSON", "message": f"Non-JSON HTTP {status} response"}
                if status in (502, 503, 504) and attempt + 1 < attempts:
                    print("LOCAL REST retry", path.split("?")[0], status, attempt + 1, flush=True)
                    time.sleep(0.5 * (attempt + 1))
                    continue
                return status, body
        raise AssertionError("Read diagnostic retry exhausted")
    status, data = call("/auth/v1/token?grant_type=password", anon, {"email": email, "password": "DesktopFixture123"})
    if status != 200:
        print("LOCAL AUTH TOKEN STATUS", status, flush=True)
        raise AssertionError(f"Local diagnostic token request failed: HTTP {status}")
    token = data["access_token"]
    payload = token.split(".")[1]
    claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    print("LOCAL AUTH claims role", claims.get("role"), "audience", claims.get("aud"), flush=True)
    user_id = claims["sub"]
    for path in ("/rest/v1/profiles?select=status&id=eq." + user_id,
                 "/rest/v1/user_roles?select=role_key,roles(is_staff)&user_id=eq." + user_id,
                 "/rest/v1/banner_prompts?select=id&status=eq.published",
                 "/rest/v1/rpc/my_permissions"):
        status, rows = call(path, token, {} if path.endswith("/rpc/my_permissions") else None)
        print("LOCAL REST", path.split("?")[0], status, "rows", len(rows) if isinstance(rows, list) else None,
              "code", rows.get("code") if isinstance(rows, dict) else None,
              "message", rows.get("message") if isinstance(rows, dict) else None, flush=True)
        if status != 200:
            raise AssertionError(f"Local diagnostic failed: {path.split('?')[0]} HTTP {status}")

with sync_playwright() as p:
    browser = p.chromium.launch()
    for kind, name in [("member", "Desktop Fixture Member"), ("admin", "Desktop Fixture Admin")]:
        context = browser.new_context(viewport={"width": 1440, "height": 900})
        page = context.new_page()
        email = f"desktop-{kind}@test.local"
        page.goto(BASE + "/signup")
        page.fill("#full_name", name)
        page.fill("#email", email)
        page.select_option("#country", "AE")
        page.select_option("#profession", "other")
        page.fill("#phone", "501234567")
        page.fill("input[name=password]", "DesktopFixture123")
        page.fill("input[name=confirm_password]", "DesktopFixture123")
        page.check("input[name=terms]")
        page.get_by_role("button", name="Create Account").click()
        page.wait_for_url("**/dashboard", timeout=30000)
        if kind == "admin":
            print(sql("select public.bootstrap_super_admin('desktop-admin@test.local')"), flush=True)
            diagnostic(email)
            response = page.goto(BASE + "/admin")
            print("Admin fixture navigation", response.status if response else None, page.url, "viewer",
                  page.request.get(BASE + "/api/me").json(), flush=True)
            page.locator(".fx-admin-shell").wait_for(timeout=10000)
        else:
            diagnostic(email)
            page.locator(".fx-member-shell").wait_for()
        dest = directory / f"{kind}.json"
        context.storage_state(path=str(dest))
        dest.chmod(0o600)
        context.close()
    browser.close()
print("PASS: disposable member and admin sessions created using the isolated stack")
