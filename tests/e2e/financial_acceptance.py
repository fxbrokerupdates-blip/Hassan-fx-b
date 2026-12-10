"""Real isolated public financial route acceptance, no live provider calls."""
import os, subprocess
from playwright.sync_api import sync_playwright,expect
BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
assert sql("select count(*) from public.cot_currency_positions")=="14"
assert sql("select count(*) from public.macro_observations")=="4"
assert sql("select count(*) from public.macro_latest")=="3"
assert sql("select value from public.macro_latest where provider='BIS'")=="3.25"
# Public API/database observation rows are readable but not writable.
sql("""begin;set local role anon;
  do $read_test$ begin
   if (select count(*) from public.cot_currency_positions)<>14 then raise exception 'COT read mismatch';end if;
   if (select count(*) from public.macro_latest)<>3 then raise exception 'Macro read mismatch';end if;
   if has_table_privilege('anon','public.cot_currency_positions','insert') or has_table_privilege('authenticated','public.macro_observations','update') then raise exception 'Public write grant';end if;
  end; $read_test$;rollback;""")
with sync_playwright() as p:
    b=p.chromium.launch()
    g=b.new_page(viewport={"width":1440,"height":900})
    g.goto(BASE+"/market-sentiment")
    table=g.locator(".fx-cot-table")
    expect(table.locator("tbody tr")).to_have_count(7)
    expect(table.get_by_role("row").filter(has=g.get_by_role("rowheader",name="EUR",exact=True))).to_contain_text("Net: +110")
    expect(table.get_by_role("row").filter(has=g.get_by_role("rowheader",name="EUR",exact=True))).to_contain_text("Change: +10")
    expect(g.get_by_text("Historical snapshot",exact=False)).to_be_visible()
    g.goto(BASE+"/market-intelligence")
    expect(g.get_by_text("3.25%",exact=True)).to_be_visible()
    expect(g.get_by_text("1.5%",exact=True)).to_be_visible()
    expect(g.get_by_text("Observation: 2001-02-01",exact=True)).to_have_count(2)
    expect(g.get_by_text("2.5%",exact=True)).to_have_count(0)
    expect(g.get_by_role("heading",name="COT positioning",exact=True)).to_be_visible()
    g.goto(BASE+"/market-quotes")
    chart=g.get_by_role("region",name="Historical FX charts")
    expect(chart.get_by_role("img",name="EURUSD daily reference chart")).to_be_visible()
    expect(chart.get_by_role("link",name="European Central Bank",exact=True)).to_have_attribute("href","https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html")
    expect(chart.get_by_text("not executable prices or intraday candles.",exact=False)).to_be_visible()
    chart.get_by_role("button",name="5D",exact=True).click()
    chart.get_by_role("button",name="Show chart values").click()
    expect(chart.get_by_role("table").locator("tbody tr")).to_have_count(5)
    expect(chart.get_by_role("table")).to_contain_text("2000-01-06")
    expect(chart.get_by_role("row").filter(has_text="2000-01-06")).to_contain_text("1.10550")
    expect(chart.get_by_role("link",name="Watchlist",exact=True)).to_have_count(0)
    # Test consent, local wrapper and attribution without requesting vendor data.
    g.route("https://s3.tradingview.com/**",lambda route:route.abort())
    advanced=g.get_by_role("region",name="TradingView advanced chart")
    frame=advanced.locator("iframe")
    expect(frame).to_have_count(0)
    advanced.get_by_role("button",name="Load interactive chart").click()
    expect(frame).to_have_attribute("src","/widgets/advanced-chart.html")
    expect(frame).to_have_attribute("sandbox","allow-scripts allow-popups allow-popups-to-escape-sandbox")
    expect(g.frame_locator('iframe[title="Interactive chart by TradingView"]').get_by_role("link",name="EUR/USD chart")).to_have_attribute("href","https://www.tradingview.com/symbols/EURUSD/")
    expect(advanced.get_by_text("If the chart does not load",exact=False)).to_be_visible()
    expect(advanced.get_by_role("link",name="Open chart on TradingView")).to_have_attribute("href","https://www.tradingview.com/symbols/EURUSD/")
    g.set_viewport_size({"width":390,"height":844})
    assert frame.bounding_box()["width"]<=advanced.bounding_box()["width"]
    expect(advanced.get_by_role("button",name="Hide interactive chart")).to_be_visible()
    advanced.get_by_role("button",name="Hide interactive chart").click()
    expect(frame).to_have_count(0)
    g.set_viewport_size({"width":1440,"height":900})
    sessions=g.get_by_role("region",name="Market sessions")
    for city in ["Sydney","Tokyo","London","New York"]:expect(sessions.get_by_text(city,exact=True)).to_be_visible()
    expect(sessions.get_by_text("Loading clock",exact=True)).to_have_count(0)
    expect(sessions.get_by_text("Holidays, broker hours",exact=False)).to_be_visible()
    b.close()
print("PASS populated COT/macro public routes, exact net/delta/latest observation, historical labels, read-only database grants and market-session clock")
