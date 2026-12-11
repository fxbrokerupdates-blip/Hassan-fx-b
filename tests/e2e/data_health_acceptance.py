"""Dedicated authenticated Data Health acceptance; disposable loopback stack only."""
import os, subprocess
from playwright.sync_api import sync_playwright, expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
 return subprocess.check_output(["psql","-X","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",q],text=True).strip()
# Existing rows remain intact; test sources have unique names and synthetic URLs.
sql("""insert into news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,refresh_minutes,last_success_at,next_run_at,consecutive_failures,last_error)
select 'Health fixture '||label,'https://example.invalid/health/'||label,'central_bank','trading',enabled,permitted,30,case when age is null then null else now()-make_interval(mins=>age) end,now()+interval '15 minutes',failures,err
from (values ('Healthy',true,true,10,0,null::text),('Delayed',true,true,60,0,null),('Stale',true,true,120,0,null),('Unavailable',true,true,10,1,'secret-token=fixture-private'),('Disabled',false,true,10,0,null),('Configuration required',true,false,10,0,null),('Under review',true,true,null,0,null),('Paused',false,true,10,3,'HTTP fetch failed: 403 token=fixture-private')) f(label,enabled,permitted,age,failures,err)""")
assert sql("select count(*) from news_sources where name like 'Health fixture %'")=="8"
pending=sql("select count(*) from news_articles where status='pending_review' and not is_sample")
with sync_playwright() as p:
 browser=p.chromium.launch()
 admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900}).new_page()
 member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"]).new_page()
 anon=browser.new_page()
 url="http://localhost:3100/admin/health"
 for denied in [member,anon]:
  denied.goto(url)
  expect(denied.locator("[data-health-check]")).to_have_count(0)
 admin.goto(url)
 for label in ["Healthy","Delayed","Stale","Unavailable","Disabled","Configuration required","Under review","Paused"]:
  row=admin.get_by_role("row").filter(has=admin.get_by_text("Health fixture "+label,exact=True))
  expect(row).to_have_count(1)
  expect(row).to_have_attribute("data-source-state","Unavailable" if label=="Paused" else label)
 expect(admin.get_by_text("Pending editorial review: "+pending,exact=False)).to_be_visible()
 expect(admin.get_by_text("Broker and market data coverage",exact=True)).to_be_visible()
 expect(admin.get_by_role("row").filter(has_text="Broker profiles")).to_contain_text(sql("select count(*) from brokers where not is_sample")+" records")
 expect(admin.get_by_role("row").filter(has_text="ECB exchange reference rates / currency strength")).to_contain_text(sql("select count(*) from fx_reference_rates"))
 expect(admin.get_by_role("row").filter(has_text="CFTC currency positioning")).to_contain_text(sql("select count(*) from cot_currency_positions"))
 expect(admin.get_by_role("row").filter(has_text="World Bank annual indicators")).to_contain_text(sql("select count(*) from macro_observations where provider='World Bank'"))
 expect(admin.locator('[data-health-check="News collector"]')).not_to_contain_text("Healthy")
 assert "fixture-private" not in admin.content()
 for width in [390,1440]:
  admin.set_viewport_size({"width":width,"height":900})
  assert admin.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),width
 # Induce a real database query error on the disposable stack, then restore grants.
 sql("revoke select on public.news_sources from authenticated")
 try:
  admin.reload()
  expect(admin.get_by_role("alert").filter(has_text="Source health unavailable")).to_be_visible()
  expect(admin.locator('[data-health-check="News collector"]')).to_contain_text("Failed")
 finally:
  sql("grant select on public.news_sources to authenticated")
 # Empty inventory: restrict access with a temporary restrictive policy, not destructive deletes.
 sql("create policy health_fixture_empty on public.news_sources as restrictive for select to authenticated using (false)")
 try:
  admin.reload()
  expect(admin.get_by_text("No sources configured.",exact=True)).to_be_visible()
  expect(admin.locator('[data-health-check="News collector"]')).to_contain_text("Not Configured")
 finally:
  sql("drop policy health_fixture_empty on public.news_sources")
 admin.reload()
 expect(admin.get_by_text("Health fixture Healthy",exact=True)).to_be_visible()
 browser.close()
print("PASS: authenticated Data Health eight states, database readback, redaction, errors, empty inventory, permissions and responsive layout")
