"""Create disposable browser sessions on the explicit loopback test stack only."""
import os
import subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright

BASE = "http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK") != "1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL") != "http://localhost:54321":
    raise SystemExit("Refusing fixtures outside the explicit isolated local stack")
directory = Path(os.environ["FX_TEST_SESSION_DIR"])
directory.mkdir(mode=0o700, parents=True, exist_ok=True)

def sql(query):
    return subprocess.check_output(["psql", "-h", "localhost", "-p", "55433", "-U", "postgres", "-d", "app", "-v", "ON_ERROR_STOP=1", "-tAc", query], text=True).strip()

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
            sql("select public.bootstrap_super_admin('desktop-admin@test.local')")
            page.goto(BASE + "/admin")
            page.locator(".fx-admin-shell").wait_for()
        else:
            page.locator(".fx-member-shell").wait_for()
        dest = directory / f"{kind}.json"
        context.storage_state(path=str(dest))
        dest.chmod(0o600)
        context.close()
    browser.close()
print("PASS: disposable member and admin sessions created using the isolated stack")
