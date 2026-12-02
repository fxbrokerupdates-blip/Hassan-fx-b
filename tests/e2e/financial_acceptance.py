"""Real isolated public financial route acceptance, no live provider calls."""
import os, subprocess
from playwright.sync_api import sync_playwright,expect
BASE="http://localhost:3100"
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
    return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
assert sql("select count(*) from public.cot_currency_positions")=="0"
assert sql("select count(*) from public.macro_observations")=="0"
try:
    # Explicit synthetic dates/values only in the isolated database; no financial claims.
    sql("""insert into public.cot_currency_positions(currency,period,open_interest,asset_long,asset_short,leveraged_long,leveraged_short)
       select c, date '2001-01-01'+d, 1000, 200+d*10,100,300,200+d*10
       from unnest(array['AUD','CAD','CHF','EUR','GBP','JPY','NZD']) c cross join generate_series(0,1)d;
       insert into public.macro_observations(provider,area,indicator,period,value) values
       ('BIS','US','policy_rate','2001-01-01',2.5),('BIS','US','policy_rate','2001-02-01',3.25),
       ('ECB','XM','deposit_rate','2001-02-01',1.5),('World Bank','US','gdp_growth','2000-01-01',2.75);""")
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
        sessions=g.get_by_role("region",name="Market sessions")
        for city in ["Sydney","Tokyo","London","New York"]:expect(sessions.get_by_text(city,exact=True)).to_be_visible()
        expect(sessions.get_by_text("Loading clock",exact=True)).to_have_count(0)
        expect(sessions.get_by_text("Holidays, broker hours",exact=False)).to_be_visible()
        b.close()
    print("PASS populated COT/macro public routes, exact net/delta/latest observation, historical labels, read-only database grants and market-session clock")
finally:
    sql("delete from public.cot_currency_positions where period between '2001-01-01' and '2001-01-02';delete from public.macro_observations where period in ('2000-01-01','2001-01-01','2001-02-01');")
