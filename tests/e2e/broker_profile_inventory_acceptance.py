"""Exercise every active public inventory identity in disposable CI, never production."""
import json,os,re,subprocess
from datetime import datetime, timezone
from pathlib import Path
from playwright.sync_api import sync_playwright,expect
assert os.environ.get("FX_ISOLATED_STACK")=="1" and os.environ.get("NEXT_PUBLIC_SUPABASE_URL")=="http://localhost:54321"
def sql(q):
 return subprocess.check_output(["psql","-X","-qAt","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
def lit(x): return "'"+str(x).replace("'","''")+"'"
rows=json.loads((Path(__file__).parents[2]/"research/broker-profile-inventory-2026-12-04.json").read_text())
assert len(rows)==100 and len({r["slug"] for r in rows})==100
assert all(r['research'] and r['research']['facts'] for r in rows), 'Every broker must have explicit evidence or an explicitly identified unresolved source'
for r in rows:
 research=r["research"] or {}
 # These rows are isolated test copies of publicly listed identities, not production writes.
 sql("insert into brokers(slug,name,website_url,profile_facts,is_sample) values ("+lit(r["slug"])+","+lit(r["name"])+","+(lit(research["url"]) if research.get("url") else "null")+","+lit(json.dumps(research.get("facts",[])))+"::jsonb,false) on conflict(slug) do update set profile_facts=excluded.profile_facts")
# Persist the first whole, independently reviewed profile, including logo and directory fields.
reviewed=next(r for r in rows if r["slug"]=="key-to-trading")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/key-to-trading-reviewed-2026-12-05.sql")],check=True)
 actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug='key-to-trading'"))
 for key,value in reviewed["profile"].items():
  if key=="last_verified_at":
   assert datetime.fromisoformat(actual[key])==datetime.fromisoformat(value),(key,actual[key],value)
  else: assert actual[key]==value,(key,actual[key],value)
 assert actual["profile_facts"]==reviewed["research"]["facts"]
print("PASS complete first-profile database persistence and idempotence")
jm=next(r for r in rows if r["slug"]=="justmarkets")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/justmarkets-reviewed-2026-12-05.sql")],check=True)
 actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug='justmarkets'"))
 for key,value in jm["profile"].items():
  if key=="last_verified_at": assert datetime.fromisoformat(actual[key])==datetime.fromisoformat(value)
  else: assert actual[key]==value,(key,actual[key],value)
 assert actual["profile_facts"]==jm["research"]["facts"]
print("PASS JustMarkets exact complete profile persistence and idempotence")
scoped=json.loads("[{\"slug\":\"fxglobe\",\"profile\":{\"website_url\":\"https://www.fxglobe.eu\",\"logo_url\":\"/images/brokers/fxglobe.png\",\"platforms\":[\"MetaTrader 4\",\"WebTrader\"],\"account_types\":[\"Pathfinder\",\"Navigator\",\"Infinity\",\"Equities\"],\"instruments\":[\"Forex CFDs\",\"Index CFDs\",\"Metal CFDs\",\"Commodity CFDs\",\"Share CFDs\",\"Cash equities\"],\"payment_methods\":[\"SEPA\",\"SWIFT\",\"Mastercard\",\"Visa\",\"Neteller\",\"Skrill\"],\"min_deposit\":\"EUR 500 (Pathfinder; other accounts differ)\",\"headquarters\":\"Limassol, Cyprus\",\"short_description\":\"FXGlobe Limited offers three CFD accounts and a separately disclosed cash equities account. Account conditions and residence restrictions apply.\"}},{\"slug\":\"mitrade\",\"profile\":{\"website_url\":\"https://www.mitrade.eu\",\"logo_url\":\"/images/brokers/mitrade.png\",\"platforms\":[\"Mitrade WebTrader\",\"Mitrade mobile app\"],\"account_types\":[\"Standard\",\"Professional\"],\"instruments\":[\"Forex CFDs\",\"Commodity CFDs\",\"Index CFDs\",\"Share CFDs\",\"ETF CFDs\"],\"payment_methods\":[\"Visa\",\"Mastercard\",\"Skrill\",\"Neteller\",\"Bank transfer\"],\"min_deposit\":null,\"headquarters\":\"Limassol, Cyprus\",\"short_description\":\"Mitrade EU Limited provides its proprietary platform for eligible EEA individual clients. Exact account and instrument conditions apply.\"}},{\"slug\":\"iforex\",\"profile\":{\"website_url\":\"https://www.iforex.eu\",\"logo_url\":\"/images/brokers/iforex.png\",\"platforms\":[\"iFOREX Europe trading platform\",\"iFOREX Europe mobile app\"],\"account_types\":[],\"instruments\":[\"Forex CFDs\",\"Commodity CFDs\",\"Share CFDs\",\"Index CFDs\",\"ETF CFDs\",\"Crypto CFDs\"],\"payment_methods\":[\"Credit/debit cards\",\"Bank transfer\",\"Selected electronic payment methods\"],\"min_deposit\":\"Varies by country and account; shown after registration\",\"headquarters\":\"Limassol, Cyprus\",\"short_description\":\"iFOREX Europe is the trading name of ICFD Ltd. Published CFD costs and funding options depend on the instrument, account and residence.\"}}]")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/broker-public-disclosures-batch-2026-12-05.sql")],check=True)
 for item in scoped:
  rr=next(r for r in rows if r["slug"]==item["slug"])
  actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug="+lit(item["slug"])))
  assert actual["last_verified_at"] is None
  assert all(actual[k]==v for k,v in item["profile"].items()),item["slug"]
  previous_lengths={"fxglobe":23,"iforex":9,"m4markets":1,"mitrade":10}
  assert actual["profile_facts"]==rr["research"]["facts"][:previous_lengths[item["slug"]]]
print("PASS three scoped current broker imports, exact logo paths and replay; no full-profile verification promotion")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/broker-account-evidence-followup-2026-12-05.sql")],check=True)
 for slug in ["fxglobe","mitrade","iforex","m4markets"]:
  rr=next(r for r in rows if r["slug"]==slug)
  actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug="+lit(slug)))
  previous_count={"fxglobe":30,"iforex":13}.get(slug,len(rr["research"]["facts"]))
  assert actual["last_verified_at"] is None and actual["profile_facts"]==rr["research"]["facts"][:previous_count]
  assert actual["logo_url"]==rr["logo_url"]
  if slug=="m4markets":
   expected=json.loads("{\"website_url\":\"https://m4markets.eu\",\"logo_url\":\"/images/brokers/m4markets.png\",\"platforms\":[\"cTrader\"],\"account_types\":[\"Standard\",\"Premium\",\"VIP\"],\"instruments\":[\"Forex CFDs\",\"Commodity CFDs\",\"Index CFDs\"],\"payment_methods\":[\"Bank wire\",\"Visa\",\"Mastercard\",\"Skrill\",\"iDEAL\",\"Przelewy24\",\"Giropay\",\"Klarna\",\"Rapid Transfer\",\"Paysafecard\"],\"min_deposit\":\"EUR 100 (Standard; higher tiers differ)\",\"headquarters\":\"Limassol, Cyprus\",\"short_description\":\"M4Markets EU is operated by Harindale Ltd. Three primary CFD account tiers are published; Standard and Premium spread disclosures conflict and remain under review.\"}")
   assert all(actual[k]==v for k,v in expected.items())
print("PASS four public evidence follow-up imports and replay, preserving unresolved and conflicting terms")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/liteforex-public-evidence-2026-12-05.sql")],check=True)
 lf=next(r for r in rows if r["slug"]=="liteforex")
 actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug=\'liteforex\'"))
 assert actual["last_verified_at"] is None and actual["profile_facts"]==lf["research"]["facts"]
print("PASS LiteForex scoped evidence and conflicting spread withholding")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/broker-field-classification-batch-01-2026-12-05.sql")],check=True)
 for slug in ["activtrades","acy","admirals","amana","anzo-capital","atfx","avatrade","axi","axiory","blackbull","iforex","fxglobe"]:
  rr=next(r for r in rows if r["slug"]==slug)
  actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug="+lit(slug)))
  assert actual["last_verified_at"] is None and actual["profile_facts"]==rr["research"]["facts"]
print("PASS ten-broker public evidence batch and two explicit field-state markers persisted exactly; no whole-profile promotion")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/broker-field-classification-batch-02-2026-12-05.sql")],check=True)
 for slug in ["blueberry","capex","capital-com","cfi","charles-schwab","cmc-markets","colmex-pro","d-prime","dukascopy","easymarkets"]:
  rr=next(r for r in rows if r["slug"]==slug)
  actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug="+lit(slug)))
  assert actual["last_verified_at"] is None and actual["profile_facts"]==rr["research"]["facts"]
print("PASS second ten-broker evidence batch and exact replay, preserving Colmex new-client restriction")
# Replay the separately reviewed LX Prime account-data import. It must not set whole-profile verification.
lx=next(r for r in rows if r["slug"]=="lirunex")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/lirunex-lxprime-account-import-2026-12-05.sql")],check=True)
 actual=json.loads(sql("select to_jsonb(b)::text from brokers b where slug='lirunex'"))
 assert actual["website_url"]==lx["website_url"] and actual["account_types"]==["LX Standard","LX Prime","LX Pro"]
 assert actual["instruments"]==["Forex CFDs","Index CFDs","Commodity CFDs","Share CFDs"] and actual["payment_methods"]==["Bank transfer","Mastercard","Visa"]
 assert actual["min_deposit"]=="EUR/USD 300 (LX Standard)" and actual["profile_facts"]==lx["research"]["facts"]
 assert actual["last_verified_at"] is None
print("PASS scoped LX Prime account import and replay without whole-profile verification")
# Exercise the exact versioned regulator import, not a recreated fixture statement.
# Isolated stack only, and the repeat must not duplicate or promote a record.
regfile=Path(__file__).parents[2]/"research/broker-regulator-batch-four-2026-12-05.sql"
reg_expected=[
 ("gbe-brokers","240/14","GBE Brokers Ltd","40644"),
 ("go-markets","322/17","GO Markets Ltd","42449"),
 ("iforex","143/11","ICFD Ltd","37660"),
 ("ingot-brokers","462/25","Ingot Brokers Europe Ltd","101696"),
]
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(regfile)],check=True)
 for slug,licence,entity,entry in reg_expected:
  evidence=json.loads(sql("select coalesce(jsonb_agg(jsonb_build_array(r.legal_entity,r.status,r.verification_url,r.verified_at)),'[]'::jsonb)::text from public.broker_regulations r join public.brokers b on b.id=r.broker_id where b.slug="+lit(slug)+" and not b.is_sample and r.regulator='CySEC' and r.license_number="+lit(licence)))
  assert evidence==[[entity,"unverified","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/"+entry+"/",None]],("regulator import parity/idempotence",slug,evidence)
print("PASS four exact regulator imports, preserved unverified status, replay idempotence")

# Replay actual reviewed update against exact existing rows, not newly asserted generic licenses.
for slug,reg,entity,lic,jur,url in [
 ("admirals","CySEC","Admirals Europe Ltd","201/13","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37716"),
 ("colmex-pro","CySEC","Colmex Pro Ltd","123/10","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37695/"),
 ("errante","CySEC","Notely Trading Ltd","383/20","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86468/"),
 ("etoro","CySEC","Etoro (Europe) Ltd","109/10","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/"),
 ("finpros","CySEC","Finquotes Financial (Cyprus) Ltd","418/22","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/94428/"),
 ("fortrade","CySEC","Fortrade Cyprus Ltd","385/20","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86639/"),
 ("fxglobe","CySEC","FXGLOBE Ltd","205/13","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37672/"),
 ("fxopen","CySEC","FXOpen EU Ltd","194/13","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37576/"),
 ("gbe-brokers","CySEC","GBE Brokers Ltd","240/14","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40644/"),
 ("go-markets","CySEC","GO Markets Ltd","322/17","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42449/"),
 ("iforex","CySEC","ICFD Ltd","143/11","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37660/"),
 ("ingot-brokers","CySEC","Ingot Brokers Europe Ltd","462/25","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/101696/"),
 ("key-to-trading","CySEC","Kleis EU Ltd","436/23","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/95736/"),
 ("lirunex","CySEC","Lirunex Ltd","338/17","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/44669/"),
 ("naga","CySEC","Naga Markets Europe Ltd","204/13","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37704/"),
 ("oexn","CySEC","OEXN Limited","423/22","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/93856/"),
 ("xtrend","CySEC","Rynat Trading Ltd","303/16","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80163/"),
 ("avatrade","CMA","Ava Trade Kenya Limited","262","Kenya","https://licensees.cma.or.ke/licenses/5/?q=262"),
 ("ig","DFSA","IG Limited","F001780","Dubai (DIFC), UAE","https://www.dfsa.ae/public-register/firms/ig-limited"),
 ("squaredfinancial","CySEC","Squared Financial (CY) Ltd","329/17","Cyprus","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/"),
 ("amana","DFSA","Amana Financial Services (Dubai) Limited","F003269","Dubai (DIFC), UAE","https://www.dfsa.ae/public-register/firms/amana-financial-services-dubai-limited"),
 ("axi","DFSA","AxiCorp Financial Services Pty Ltd","F003742","Dubai (DIFC), UAE","https://www.dfsa.ae/public-register/firms/axicorp-financial-services-pty-ltd"),
 ("cmc-markets","DFSA","CMC Markets Middle East Limited","F002740","Dubai (DIFC), UAE","https://www.dfsa.ae/public-register/firms/cmc-markets-middle-east-limited")]:
 sql("insert into broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url) select id,"+",".join(map(lit,[reg,entity,lic,jur,"unverified",url]))+" from brokers where slug="+lit(slug)+" and not exists(select 1 from broker_regulations where broker_id=brokers.id and regulator="+lit(reg)+" and license_number="+lit(lic)+")")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-current-review-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='ig' and r.license_number='F001780' and r.status='verified' and r.verified_at='2026-12-05T03:25:12.934529Z'")=="1"
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='squaredfinancial' and r.license_number='329/17' and r.status='unverified' and r.verified_at is null")=="1"
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-dfsa-review-batch-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug in ('amana','axi','cmc-markets') and r.regulator='DFSA' and r.status='verified' and r.verified_at is not null")=="3"
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-cma-review-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='avatrade' and r.license_number='262' and r.regulator='CMA' and r.status='verified' and r.verified_at='2026-12-05T03:38:37.751981Z'")=="1"
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-cysec-reviewed-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations where regulator='CySEC' and status='verified'")=="17"
print("PASS 17 reviewed CySEC exact status updates, replay and renunciation guard")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-small-groups-reviewed-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations where regulator='CMA' and status='verified'")=="4"
 assert sql("select count(*) from broker_regulations where regulator='MAS' and status='unverified' and license_number is null and verified_at is null")=="4"
 assert sql("select count(*) from broker_regulations where regulator='DFSA' and license_number='F004403' and status='unverified' and verified_at is null")=="1"
print("PASS small regulator group exact replay; missing licence and withdrawal cannot receive active badge")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-original-cysec-reviewed-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations where regulator='CySEC' and status='verified'")=="56"
 assert sql("select count(*) from broker_regulations where regulator='CySEC' and license_number in ('329/17','124/10') and status='unverified' and verified_at is null")=="2"
print("PASS original CySEC batch 39 exact verified licences, two renunciation flags, replay and duplicate guard")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-cysec-exceptions-reviewed-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations where regulator='CySEC' and status='verified'")=="61"
print("PASS all 63 original CySEC dispositions; 61 verified and two renunciation flags")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-asic-reviewed-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations where regulator='ASIC' and status='verified'")=="3"
print("PASS official ASIC current extract exact identity and replay")
# Persist all 15 formerly absent original identities without false verification.
unresolved_rows=json.loads("[[\"activtrades\",\"FCA\",\"ActivTrades Plc\",\"434413\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/robo-investor-clone-fca-authorised-firm-clone-fca-authorised-firm\"],[\"charles-schwab\",\"CFTC\",\"Charles Schwab Futures and Forex LLC\",null,\"United States\",\"https://www.cftc.gov/sites/default/files/2026-11/01%20-%20FCM%20Webpage%20Update%20-%20September%202026.pdf\"],[\"d-prime\",\"FCA\",\"D Prime Vanuatu Limited\",null,\"United Kingdom\",\"https://www.fca.org.uk/news-warnings-glossary/d\"],[\"dukascopy\",\"FINMA\",\"Dukascopy Bank SA\",null,\"Switzerland\",\"https://www.finma.ch/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?la=de\"],[\"equiti\",\"FCA\",\"Equiti Capital UK Limited\",\"528328\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/fx-digital-fx-digitalcom-clone-fca-authorised-firm\"],[\"fbs\",\"FSA\",\"FBS Trading (Seychelles) Ltd\",null,\"Seychelles\",\"https://fsaseychelles.sc/regulated-entities/capital-markets\"],[\"hantec-markets\",\"FCA\",\"Hantec Markets Limited\",\"502635\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/live-forex-times-clone-fca-authorised-firm\"],[\"hycm\",\"FCA\",\"HYCM Capital Markets (UK) Limited\",\"186171\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/hycmcapitalmarkets-clone-fca-authorised-firm\"],[\"moneta-markets\",\"FSA\",\"Moneta Markets Ltd\",null,\"Seychelles\",\"https://fsaseychelles.sc/regulated-entities/capital-markets\"],[\"pu-prime\",\"FSA\",\"PU Prime Limited\",null,\"Seychelles\",\"https://fsaseychelles.sc/regulated-entities/capital-markets\"],[\"spreadex\",\"FCA\",\"Spreadex Limited\",\"190941\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/spreadex-ukcom-clone-fca-authorised-firm\"],[\"tastyfx\",\"CFTC\",\"tastyfx LLC\",null,\"United States\",\"https://www.cftc.gov/sites/default/files/2026-11/01%20-%20FCM%20Webpage%20Update%20-%20September%202026.pdf\"],[\"tmgm\",\"FSA\",\"Trademax Global Markets (SE) Limited\",null,\"Seychelles\",\"https://fsaseychelles.sc/regulated-entities/capital-markets\"],[\"trade-nation\",\"FCA\",\"Trade Nation Financial UK Ltd\",\"525164\",\"United Kingdom\",\"https://www.fca.org.uk/news/warnings/tradenauscom-tradenationfxscom-pctradenationfxcc-clone-fca-authorised-firm\"],[\"trive\",\"MFSA\",\"Trive Financial Services Europe Limited\",null,\"Malta\",\"https://www.mfsa.mt/publication/regulatory-action-against-trive-financial-services-europe-limited-the-company/\"]]")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-unresolved-original-import-2026-12-05.sql")],check=True)
 for slug,reg,entity,lic,jur,url in unresolved_rows:
  vals=json.loads(sql("select coalesce(jsonb_agg(jsonb_build_array(r.legal_entity,r.license_number,r.jurisdiction,r.verification_url,r.status,r.verified_at)),'[]'::jsonb)::text from broker_regulations r join brokers b on b.id=r.broker_id where b.slug="+lit(slug)+" and r.regulator="+lit(reg)))
  assert vals==[[entity,lic,jur,url,"unverified",None]],(slug,vals)
print("PASS 15 missing original regulatory rows restored with no verification promotion and exact replay")
for _ in range(2):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(Path(__file__).parents[2]/"research/regulator-finma-vfsc-2026-12-05.sql")],check=True)
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='d-prime' and r.regulator in ('FCA','VFSC') and r.status='unverified' and r.license_number is null and r.verified_at is null")=="2"
 assert sql("select count(*) from broker_regulations r join brokers b on b.id=r.broker_id where b.slug='dukascopy' and r.regulator='FINMA' and r.verification_url="+lit("https://www.finma.ch/fr/~/media/finma/dokumente/bewilligungstraeger/pdf/beh.pdf?hash=BFE26CE88A3155CBEF75798253490020&sc_lang=fr")+" and r.status='unverified' and r.license_number is null and r.verified_at is null")=="1"
print("PASS exact FINMA/VFSC evidence persistence, UK warning preservation and no fabricated licence identifier")
sql("""do $test$ begin begin
 insert into broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url)
 select broker_id,upper(regulator)||' ',legal_entity,lower(license_number)||' ',jurisdiction,'unverified',verification_url from broker_regulations where regulator='DFSA' and license_number='F001780';
 raise exception 'Duplicate accepted';
exception when unique_violation then null; end; end $test$;""")
print("PASS four reviewed DFSA authorisations, normalized duplicate rejection, exact row replay and Squared Financial restriction preservation")

# Replay the two newest versioned research batches against the isolated database.
# Require exact evidence readback, preserve whole-profile approvals, and check replay.
root=Path(__file__).parents[2]
batch=root/"research/broker-data-finalization-batch-01-2026-12-07.sql"
incoming=json.loads(batch.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
wave=root/"research/broker-remaining-groups-wave-05-2026-12-05.sql"
wave_incoming=json.loads(wave.read_text().split("jsonb_each('",1)[1].split("'::jsonb) LOOP",1)[0].replace("''","'"))
assert len(incoming)==11 and len({x["slug"] for x in incoming})==10
assert len(wave_incoming)==5
scoped_deposits=root/"research/broker-scoped-deposits-2026-12-07.sql"
deposit_incoming=json.loads(scoped_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(deposit_incoming)==9 and len({x["slug"] for x in deposit_incoming})==4
scoped_deposits_two=root/"research/broker-scoped-deposits-batch-02-2026-12-07.sql"
deposit_two_incoming=json.loads(scoped_deposits_two.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(deposit_two_incoming)==10 and len({x["slug"] for x in deposit_two_incoming})==10
assert not ({x["slug"] for x in deposit_incoming} & {x["slug"] for x in deposit_two_incoming})
deposit_incoming+=deposit_two_incoming
regulatory=root/"research/regulator-exact-listing-restrictions-2026-12-07.sql"
regulatory_incoming=json.loads(regulatory.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(regulatory_incoming)==8
# Run the existing official RSS worker database acceptance, including the new access-denial policy.
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(root/"tests/db/official_news_worker.sql")],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(root/"tests/db/official_news_worker_runtime.sql")],check=True)
def snapshot():
 return json.loads(sql("select jsonb_object_agg(slug,jsonb_build_object('facts',profile_facts,'approved',last_verified_at,'deposit',min_deposit))::text from brokers where not is_sample"))
before=snapshot()
reg_before=sql("select jsonb_agg(to_jsonb(r) order by r.id)::text from broker_regulations r")
for row in rows:
 assert before[row["slug"]]["facts"]==row["research"]["facts"],("Original inventory mismatch",row["slug"])
for file in (wave,batch,scoped_deposits,regulatory,scoped_deposits_two):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(file)],check=True)
reconciled=root/"research/broker-existing-evidence-deposit-reconciliation-2026-12-07.sql"
reconciled_incoming=json.loads(reconciled.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(reconciled_incoming)==8
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(reconciled)],check=True)
restrictions=root/"research/broker-regulator-batch-entity-restrictions-2026-12-07.sql"
restriction_incoming=json.loads(restrictions.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(restriction_incoming)==3
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(restrictions)],check=True)
new_deposits=root/"research/broker-scoped-deposit-batch-03-2026-12-07.sql"
new_deposit_incoming=json.loads(new_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert sum("deposit" in x for x in new_deposit_incoming)==5
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(new_deposits)],check=True)
fourth_deposits=root/"research/broker-scoped-deposit-batch-04-2026-12-07.sql"
fourth_deposit_incoming=json.loads(fourth_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(fourth_deposit_incoming)==5
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(fourth_deposits)],check=True)
fifth_deposits=root/"research/broker-scoped-deposit-batch-05-2026-12-07.sql"
fifth_deposit_incoming=json.loads(fifth_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(fifth_deposit_incoming)==6
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(fifth_deposits)],check=True)
priority_evidence=root/"research/broker-priority-profile-evidence-2026-12-07.sql"
priority_incoming=json.loads(priority_evidence.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(priority_incoming)==5
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(priority_evidence)],check=True)
sixth_deposits=root/"research/broker-scoped-deposit-batch-06-2026-12-07.sql"
sixth_deposit_incoming=json.loads(sixth_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(sixth_deposit_incoming)==3
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(sixth_deposits)],check=True)
seventh_deposits=root/"research/broker-scoped-deposit-batch-07-2026-12-07.sql"
seventh_deposit_incoming=json.loads(seventh_deposits.read_text().split("DECLARE incoming jsonb := '",1)[1].split("'::jsonb;",1)[0].replace("''","'"))
assert len(seventh_deposit_incoming)==6
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(seventh_deposits)],check=True)
after=snapshot()
for file in (wave,batch,scoped_deposits,regulatory,scoped_deposits_two):
 subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(file)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(reconciled)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(restrictions)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(new_deposits)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(fourth_deposits)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(fifth_deposits)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(priority_evidence)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(sixth_deposits)],check=True)
subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(seventh_deposits)],check=True)
assert snapshot()==after,"Research replay changed evidence or approvals"
for item in seventh_deposit_incoming:
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
 assert all(f in after[item["slug"]]["facts"] for f in item["facts"]),item["slug"]
for item in sixth_deposit_incoming:
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
 assert all(f in after[item["slug"]]["facts"] for f in item["facts"]),item["slug"]
for item in priority_incoming:
 assert item["fact"] in after[item["slug"]]["facts"],item["slug"]
for item in fifth_deposit_incoming:
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
 assert all(f in after[item["slug"]]["facts"] for f in item["facts"]),item["slug"]
for item in fourth_deposit_incoming:
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
 assert all(f in after[item["slug"]]["facts"] for f in item["facts"]),item["slug"]
for item in new_deposit_incoming:
 assert item["fact"] in after[item["slug"]]["facts"]
 if "deposit" in item: assert after[item["slug"]]["deposit"]==item["deposit"]
for item in restriction_incoming:
 assert item["fact"] in after[item["slug"]]["facts"]
for item in reconciled_incoming:
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
assert sql("select jsonb_agg(to_jsonb(r) order by r.id)::text from broker_regulations r")==reg_before,"Regulatory status or licence unexpectedly changed"
# New explicit withdrawal disposition is applied only after the unchanged legacy replay assertions.
withdrawal=root/"research/broker-regulator-batch-dfsa-withdrawal-2026-12-07.sql"
other_before=sql("select jsonb_agg(to_jsonb(r) order by r.id)::text from broker_regulations r where not (r.regulator='DFSA' and r.license_number='F004403')")
for _ in range(2): subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(withdrawal)],check=True)
assert sql("select count(*) from broker_regulations where regulator='DFSA' and license_number='F004403' and status='withdrawn' and verified_at is null")=="1"
assert sql("select jsonb_agg(to_jsonb(r) order by r.id)::text from broker_regulations r where not (r.regulator='DFSA' and r.license_number='F004403')")==other_before
print("PASS exact withdrawal disposition, no active verification promotion, unrelated entities preserved and idempotent replay")
observations=root/"research/broker-regulator-batch-disposition-observations-2026-12-07.sql"
for _ in range(2): subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(observations)],check=True)
assert sql("select count(*) from broker_regulations where observed_disposition in ('restricted','renunciation_review') and status='unverified' and verified_at is null")=="3"
assert sql("select count(*) from broker_regulations where observed_disposition is not null and status='verified'")=="0"
sql("DO $disposition_test$ BEGIN BEGIN UPDATE broker_regulations SET disposition_summary=NULL WHERE observed_disposition='restricted'; RAISE EXCEPTION 'Missing disposition evidence accepted'; EXCEPTION WHEN check_violation THEN NULL; END; END $disposition_test$")
assert sql("select count(*) from broker_regulations where observed_disposition='restricted' and disposition_summary is not null")=="1"
for item in regulatory_incoming:
 assert item["fact"] in after[item["slug"]]["facts"],item["slug"]
assert before.keys()==after.keys()
for slug in before:
 assert before[slug]["approved"]==after[slug]["approved"],slug
 assert all(f in after[slug]["facts"] for f in before[slug]["facts"]),slug
for item in incoming:
 assert item["fact"] in after[item["slug"]]["facts"],item["slug"]
for slug,facts in wave_incoming.items():
 assert all(f in after[slug]["facts"] for f in facts),slug
for item in deposit_incoming:
 assert item["fact"] in after[item["slug"]]["facts"],item["slug"]
 assert after[item["slug"]]["deposit"]==item["deposit"],item["slug"]
for slug in before:
 if slug not in {x["slug"] for x in deposit_incoming+reconciled_incoming+fourth_deposit_incoming+fifth_deposit_incoming+sixth_deposit_incoming+seventh_deposit_incoming+[x for x in new_deposit_incoming if "deposit" in x]}: assert before[slug]["deposit"]==after[slug]["deposit"],slug
# Compare the browser against the exact persisted evidence only after checking
# the original inventory and the new import independently.
for row in rows:
 row["research"]["facts"]=after[row["slug"]]["facts"]
print("PASS latest research SQL replay, exact evidence readback and no approval promotion")

# Genuine publisher digital-use logo; verify bytes, exact mapping and idempotence.
import hashlib
saxo_logo=root/"public/images/brokers/saxo.png"
assert hashlib.sha256(saxo_logo.read_bytes()).hexdigest()=="15b045d5fbbae918252250063c1721a72fba0d8c6a3bf54557df1db2db1faf8e"
assert saxo_logo.read_bytes()[:8]==b"\x89PNG\r\n\x1a\n"
assert int.from_bytes(saxo_logo.read_bytes()[16:20],"big")==360
assert int.from_bytes(saxo_logo.read_bytes()[20:24],"big")==161
logo_before=sql("select jsonb_object_agg(slug,logo_url)::text from brokers where slug<>'saxo' and not is_sample")
for _ in range(2): subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(root/"research/broker-saxo-logo-2026-12-07.sql")],check=True)
assert sql("select count(*) from brokers where slug='saxo' and logo_url='/images/brokers/saxo.png' and last_verified_at is null")=="1"
assert sql("select jsonb_object_agg(slug,logo_url)::text from brokers where slug<>'saxo' and not is_sample")==logo_before
xtb_logo=root/"public/images/brokers/xtb.png"
assert hashlib.sha256(xtb_logo.read_bytes()).hexdigest()=="74f17e6efcab2b09216277edf0b1633d1bd8bf537a5be1590f89c3276770b005"
assert xtb_logo.read_bytes()[:8]==b"\x89PNG\r\n\x1a\n"
assert int.from_bytes(xtb_logo.read_bytes()[16:20],"big")==400
assert int.from_bytes(xtb_logo.read_bytes()[20:24],"big")==160
other_logos=sql("select jsonb_object_agg(slug,logo_url)::text from brokers where slug<>'xtb' and not is_sample")
for _ in range(2): subprocess.run(["psql","-X","-q","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-f",str(root/"research/broker-xtb-logo-2026-12-07.sql")],check=True)
assert sql("select count(*) from brokers where slug='xtb' and logo_url='/images/brokers/xtb.png' and last_verified_at is null")=="1"
assert sql("select jsonb_object_agg(slug,logo_url)::text from brokers where slug<>'xtb' and not is_sample")==other_logos
out=Path(os.environ["FX_DESKTOP_ARTIFACTS"])/"broker-profiles"
out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
 browser=p.chromium.launch()
 page=browser.new_page(viewport={"width":1440,"height":900})
 for r in rows:
  response=page.goto("http://localhost:3100/brokers/"+r["slug"],wait_until="domcontentloaded")
  assert response and response.status==200,r["slug"]
  expect(page.locator("#broker-profile-facts")).to_be_visible()
  if r["slug"]=="fxpesa":
   expect(page.get_by_role("img",name="FXPesa logo unavailable").first).to_be_visible()
   expect(page.locator("[data-broker-logo-fallback]").first).to_contain_text("FXP")
  if r["slug"] in {x["slug"] for x in deposit_incoming+reconciled_incoming+fourth_deposit_incoming+fifth_deposit_incoming+sixth_deposit_incoming+seventh_deposit_incoming+[x for x in new_deposit_incoming if "deposit" in x]}:
   expect(page.locator("#broker-details").get_by_text(after[r["slug"]]["deposit"],exact=True)).to_be_visible()
  coverage=page.locator("#broker-field-coverage")
  assert coverage.count()==1,("Profile evidence failed strict validation",r["slug"])
  expect(coverage).to_be_visible()
  coverage.locator("summary").click()
  expect(coverage.locator("[data-field-state]").first).to_be_visible()
  if r["slug"]=="iforex": expect(coverage.locator('[data-field-state="Not publicly disclosed"]').filter(has_text="Minimum deposit")).to_have_count(1)
  if r["slug"] in ["fxglobe","colmex-pro"]: expect(coverage.locator('[data-field-state="Not applicable"]').filter(has_text="FX pip spread")).to_have_count(1)
  for state in ["Verified","Under review","Not publicly disclosed","Not applicable"]:
   assert int(coverage.locator('[data-state-count="'+state+'"]').inner_text())==coverage.locator('[data-field-state="'+state+'"]').count(),(r["slug"],state)
  for item in coverage.locator('[data-field-state="Verified"],[data-field-state="Not publicly disclosed"],[data-field-state="Not applicable"]').all():
   expect(item.get_by_role("link",name="Evidence",exact=False).first).to_be_visible()
  coverage.locator("summary").click()
  expect(page.get_by_role("link",name="Official-source reference").first).to_be_visible()
  # Compare every rendered fact, including withheld values and safe source-link attributes.
  # A section heading or one reference alone cannot prove complete rendering.
  facts=r["research"]["facts"]
  articles=page.locator("#broker-profile-facts article")
  expect(articles).to_have_count(len(facts))
  rendered=articles.evaluate_all("""nodes => nodes.map(node => {
   const p=[...node.querySelectorAll("p")].map(x=>x.textContent);
   const a=node.querySelector("a");
   return [p[0],p[1],p[3],p[4],p[5],a?.getAttribute("href"),a?.getAttribute("target"),a?.getAttribute("rel")];
  })""")
  expected=[[((f["account"]+" · ") if f.get("account") else "")+f["field"],
   f["entity"]+" · "+f["jurisdiction"],
   "Value not established" if f["status"] in ("conflicting","unverified") else f["value"],
   f["restrictions"],"Retrieved "+f["checkedOn"],f["source"],"_blank","noopener noreferrer nofollow"] for f in facts]
  assert sorted(rendered)==sorted(expected),("profile evidence rendering mismatch",r["slug"])
  assert json.loads(sql("select profile_facts::text from brokers where slug="+lit(r["slug"])))==r["research"]["facts"]
  assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),r["slug"]
 for slug,reg,entity,lic,jur,url in unresolved_rows:
  page.goto("http://localhost:3100/brokers/"+slug)
  section=page.locator("#broker-regulation")
  expect(section.get_by_text("Not independently checked",exact=False).first).to_be_visible()
  expect(section.get_by_text(entity,exact=False).first).to_be_visible()
 for slug,phrase in [("d-prime","UK warning, not a home-country licence"),("trive","appointment of Grant Thornton")]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text(phrase,exact=False)).to_be_visible()
 page.goto("http://localhost:3100/brokers/d-prime")
 expect(page.locator("#broker-regulation").get_by_text("company number 700238",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("UK warning, not a home-country licence",exact=False)).to_be_visible()
 page.goto("http://localhost:3100/brokers/dukascopy")
 expect(page.locator("#broker-regulation").get_by_text("30 November 2026",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("numbered-licence verification badge withheld",exact=False)).to_be_visible()
 print("PASS all 15 original identity rows public display, exact warnings, no false active badge")
 for item in scoped:
  rr=next(r for r in rows if r["slug"]==item["slug"])
  page.goto("http://localhost:3100/brokers/"+item["slug"])
  logo=page.get_by_role("img",name=rr["name"]+" logo",exact=True).first
  expect(logo).to_be_visible();logo.evaluate("(img) => img.decode()")
 print("PASS three real official logo assets decode on public profile routes")
 page.goto("http://localhost:3100/brokers/m4markets")
 logo=page.get_by_role("img",name="M4Markets logo",exact=True).first
 expect(logo).to_be_visible();logo.evaluate("(img) => img.decode()")
 for fact in ("Standard · Spread","Premium · Spread"):
  matches=page.locator("#broker-profile-facts article").filter(has=page.get_by_text(fact,exact=True))
  expect(matches.first).to_be_visible()
  for item in matches.all():
   expect(item.get_by_text("Value not established",exact=True)).to_be_visible()
  expect(page.get_by_text("From 1.2 pips in October 2025 costs disclosure",exact=True)).to_have_count(0)
  expect(page.get_by_text("From 0.8 pips in October 2025 costs disclosure",exact=True)).to_have_count(0)
 print("PASS M4Markets official logo and conflicting legal spread evidence displayed")
 page.goto("http://localhost:3100/brokers/justmarkets")
 expect(page.get_by_role("img",name="JustMarkets logo",exact=True).first).to_be_visible()
 page.get_by_role("img",name="JustMarkets logo",exact=True).first.evaluate("(img) => img.decode()")
 expect(page.locator("#broker-details").get_by_text("EUR 100 (both published accounts)",exact=True)).to_be_visible()
 expect(page.locator("#broker-details").get_by_text("Pro, Raw Spread",exact=True)).to_be_visible()
 expect(page.get_by_text("Profile recorded check:",exact=False)).not_to_contain_text("not yet verified")
 print("PASS JustMarkets complete public profile and genuine logo decode")
 page.goto("http://localhost:3100/brokers/key-to-trading")
 expect(page.get_by_role("img",name="Key to Trading logo",exact=True).first).to_be_visible()
 page.get_by_role("img",name="Key to Trading logo",exact=True).first.evaluate("(img) => img.decode()")
 expect(page.locator("#broker-details").get_by_text("EUR 100 (both published accounts)",exact=True)).to_be_visible()
 expect(page.locator("#broker-details").get_by_text("Standard, ECN RAW",exact=True)).to_be_visible()
 expect(page.locator("#broker-details").get_by_text("Bank wire, Mastercard, Visa",exact=True)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
 expect(page.get_by_text("Profile recorded check:",exact=False)).not_to_contain_text("not yet verified")
 print("PASS full first-profile public logo, account and funding fields, dated profile and reviewed licence")
 for slug,lic,entity in [["forex-com","400/21","StoneX Europe Ltd"],["fxgt","382/20","GT Investment Services Ltd"],["libertex","164/12","Indication Investments Ltd"],["plus500","250/14","Plus500CY Ltd"],["thinkmarkets","215/13","TF Global Markets (Europe) Ltd"]]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("Licensed-list entry matched",exact=False)).to_be_visible()
  page.goto("http://localhost:3100/broker-regulation?q="+lic)
  # Current database records and cached research are intentionally separate tables.
  recorded_table=page.locator("table#recorded-regulatory-status")
  expect(recorded_table).to_have_count(1)
  recorded_row=recorded_table.locator("tbody tr").filter(has_text=entity).filter(has=page.locator("td").filter(has_text=re.compile(r"^"+re.escape(lic)+r"$")))
  expect(recorded_row).to_have_count(1)
  expect(recorded_row).to_contain_text("Licensed-list entry matched")
  expect(recorded_row.locator("td").nth(2)).to_have_text(lic)
  expect(recorded_row.locator("td").nth(4)).to_contain_text("Recorded checked")
 for slug,lic,entity in [["acy","403863","ACY Securities Pty Ltd"],["blueberry","535887","Blueberry Australia Pty Ltd"],["vantage","428901","Vantage Global Prime Pty Ltd"]]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("Listed in ASIC's official current",exact=False)).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
  page.goto("http://localhost:3100/broker-regulation?q="+lic)
  row=page.locator("#recorded-regulatory-status tbody tr").filter(has_text=entity)
  expect(row).to_have_count(1)
  expect(row.locator("td").nth(2)).to_have_text(lic)
  expect(row.locator("td").nth(4)).to_contain_text("Recorded checked")
 page.goto("http://localhost:3100/brokers/ig")
 expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_role("link",name="Official authorised-firm listing")).to_have_attribute("href","https://www.dfsa.ae/public-register/firms?keywords=IG+Limited")
 page.goto("http://localhost:3100/broker-regulation?q=F001780")
 expect(page.get_by_role("row").filter(has_text="F001780")).to_contain_text("Authorised Firms listing matched")
 for slug,lic in (("amana","F003269"),("axi","F003742"),("cmc-markets","F002740")):
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_role("link",name="Official authorised-firm listing")).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
  page.goto("http://localhost:3100/broker-regulation?q="+lic)
  expect(page.get_by_role("row").filter(has_text=lic)).to_contain_text("Authorised Firms listing matched")
 page.goto("http://localhost:3100/brokers/avatrade")
 expect(page.locator("#broker-regulation").get_by_role("link",name="Official licensed category listing")).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
 for slug,lic in [["admirals","201/13"],["colmex-pro","123/10"],["errante","383/20"],["etoro","109/10"],["finpros","418/22"],["fortrade","385/20"],["fxglobe","205/13"],["fxopen","194/13"],["gbe-brokers","240/14"],["go-markets","322/17"],["iforex","143/11"],["ingot-brokers","462/25"],["key-to-trading","436/23"],["lirunex","338/17"],["naga","204/13"],["oexn","423/22"],["xtrend","303/16"]]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("Licensed-list entry matched",exact=False)).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
  page.goto("http://localhost:3100/broker-regulation?q="+lic)
  expect(page.get_by_role("row").filter(has_text=lic).filter(has_text="Licensed-list entry matched")).to_be_visible()
 for slug,lic,entity in [["atfx","285/15","ATFX Global Markets (Cy) Ltd"],["capex","292/16","Key Way Investments Ltd"],["capital-com","319/17","Capital Com SV Investments Ltd"],["cfi","179/12","Credit Financier Invest (CFI) Ltd"],["easymarkets","079/07","Easy Forex Trading Ltd"],["eightcap","246/14","Eightcap EU Ltd"],["exness","178/12","Exness (Cy) Ltd"],["finansero","190/13","Global Trade CIF Ltd"],["fp-markets","371/18","First Prudential Markets Ltd"],["fusion-markets","444/24","Fusion Markets EU Ltd"],["fxcc","121/10","FX Central Clearing Ltd"],["fxcm","392/20","Stratos Europe Ltd"],["fxgrow","214/13","Growell Capital Ltd"],["fxpro","078/07","FXPRO Financial Services Ltd"],["hfm","183/12","HF Markets (Europe) Ltd"],["ic-markets","362/18","IC Markets (EU) Ltd"],["instaforex","266/15","Instant Trading EU Ltd"],["ironfx","125/10","Notesco Financial Services Ltd"],["jfd","150/11","JFD Group Ltd"],["justmarkets","401/21","JustMarkets Ltd"],["liteforex","093/08","Liteforex (Europe) Ltd"],["lmax-global","310/16","LMAX Broker Europe Ltd"],["m4markets","301/16","Harindale Ltd"],["markets-com","092/08","Safecap Investments Ltd"],["mitrade","438/23","MiTrade EU Limited"],["multibank-group","430/23","MEX Europe Ltd"],["octa","372/18","Octa Markets Cyprus Ltd"],["oneroyal","312/16","Royal Financial Trading (Cy) Ltd"],["oqtima","406/21","Oqtima EU Ltd"],["pepperstone","388/20","Pepperstone EU Limited"],["purple-trading","271/15","L.F. Investment Ltd"],["scope-markets","339/17","SM Capital Markets Ltd"],["skilling","357/18","Skilling Ltd"],["swissquote","422/22","Swissquote Capital Markets Limited"],["tickmill","278/15","Tickmill Europe Ltd"],["trading-212","398/21","Trading 212 Markets Ltd"],["trading-com","256/14","Trading.Com Markets EU Limited"],["xm","120/10","Trading Point of Financial Instruments Ltd"],["xtb","169/12","XTB Ltd"]]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("Licensed-list entry matched",exact=False)).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
  page.goto("http://localhost:3100/broker-regulation?q="+lic)
  expect(page.get_by_role("row").filter(has_text=lic).filter(has_text="Licensed-list entry matched")).to_be_visible()
 page.goto("http://localhost:3100/brokers/trive")
 expect(page.locator("[data-regulatory-disposition]").get_by_text("Restricted activity recorded",exact=True)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Not independently checked",exact=False)).to_be_visible()
 page.goto("http://localhost:3100/brokers/orbex")
 expect(page.locator("[data-regulatory-disposition]").get_by_text("Voluntary renunciation under examination",exact=True)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Official licence entry is under examination for voluntary renunciation",exact=False)).to_be_visible()
 expect(page.locator("[data-regulatory-disposition]").get_by_text("Official indexed register records licence 124/10 under examination for voluntary renunciation",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Not independently checked",exact=False)).to_be_visible()
 for slug in ["anzo-capital","fxpesa","windsor-brokers"]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("Exact current licensed-category",exact=False)).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Recorded checked",exact=False)).to_be_visible()
 for slug in ["interactive-brokers","oanda","phillip-nova","saxo"]:
  page.goto("http://localhost:3100/brokers/"+slug)
  expect(page.locator("#broker-regulation").get_by_text("numbered-licence verification badge withheld",exact=False)).to_be_visible()
  expect(page.locator("#broker-regulation").get_by_text("Not independently checked",exact=False)).to_be_visible()
 page.goto("http://localhost:3100/brokers/multibank-group")
 expect(page.locator("#broker-regulation").get_by_text("voluntary withdrawal",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Recorded withdrawn — not active",exact=True)).to_be_visible()
 page.goto("http://localhost:3100/brokers/squaredfinancial")
 expect(page.locator("[data-regulatory-disposition]").get_by_text("Voluntary renunciation under examination",exact=True)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Under examination for voluntary renunciation on the reviewed register.",exact=False)).to_be_visible()
 expect(page.locator("[data-regulatory-disposition]").get_by_text("Official indexed CIF entry records licence 329/17 under examination for voluntary renunciation",exact=False)).to_be_visible()
 expect(page.locator("#broker-regulation").get_by_text("Not independently checked",exact=False)).to_be_visible()
 for w in (390,430,1024,1280,1366,1440,1920):
  page.set_viewport_size({"width":w,"height":900})
  for slug in ("ic-markets","key-to-trading","squaredfinancial"):
   page.goto("http://localhost:3100/brokers/"+slug)
   expect(page.locator("#broker-profile-facts")).to_be_visible()
   assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),(w,slug)
   page.screenshot(path=str(out/f"profile-{w}-{slug}.png"),full_page=True,animations="disabled")
 assert page.goto("http://localhost:3100/brokers/unknown-profile-fixture").status==404
 # Exercise existing authorized editor and public publication boundary with one disposable row.
 slug="profile-management-fixture"
 sql("insert into brokers(slug,name,is_sample) values ('"+slug+"','Profile management fixture',false)")
 broker_id=sql("select id from brokers where slug='"+slug+"'")
 admin=browser.new_context(storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"],viewport={"width":1440,"height":900}).new_page()
 member=browser.new_context(storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"]).new_page()
 # Exercise the regulation editor against a disposable record, not the reviewed entity records.
 regid=sql("insert into broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url) values ("+lit(broker_id)+",'Fixture regulator','Fixture entity','FIXTURE-REG-001','Fixture jurisdiction','unverified','https://www.dfsa.ae/public-register/firms/ig-limited') returning id")
 regedit="http://localhost:3100/admin/r/regulations/"+regid
 member.goto(regedit)
 expect(member.locator("#f-legal_entity")).to_have_count(0)
 admin.goto(regedit)
 expect(admin.locator("#f-legal_entity")).to_have_value("Fixture entity")
 admin.locator("#f-legal_entity").fill("Updated fixture entity")
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("status").filter(has_text="Saved.")).to_be_visible(timeout=15000)
 assert sql("select legal_entity from broker_regulations where id="+lit(regid))=="Updated fixture entity"
 admin.reload()
 admin.locator("#f-status").select_option("verified")
 admin.locator("#f-legal_entity").fill("")
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("alert").filter(has_text="Verified records require")).to_be_visible(timeout=15000)
 assert sql("select status from broker_regulations where id="+lit(regid))=="unverified"
 print("PASS regulation administrator edit, member denial and incomplete verification rejected")
 reviewed_id=sql("select id from brokers where slug='key-to-trading'")
 admin.goto("http://localhost:3100/admin/r/brokers/"+reviewed_id)
 expect(admin.locator("#f-logo_url")).to_have_value(reviewed["logo_url"])
 assert json.loads(admin.locator("#f-profile_facts").input_value())==reviewed["research"]["facts"]
 member.goto("http://localhost:3100/admin/r/brokers/"+reviewed_id)
 expect(member.locator("#f-profile_facts")).to_have_count(0)
 print("PASS reviewed first-profile admin readback and ordinary member denial")
 jmid=sql("select id from brokers where slug='justmarkets'")
 admin.goto("http://localhost:3100/admin/r/brokers/"+jmid)
 expect(admin.locator("#f-logo_url")).to_have_value(jm["logo_url"])
 assert json.loads(admin.locator("#f-profile_facts").input_value())==jm["research"]["facts"]
 member.goto("http://localhost:3100/admin/r/brokers/"+jmid)
 expect(member.locator("#f-profile_facts")).to_have_count(0)
 print("PASS JustMarkets exact admin readback and ordinary member denial")
 edit="http://localhost:3100/admin/r/brokers/"+broker_id
 member.goto(edit)
 expect(member.locator("#f-profile_facts")).to_have_count(0)
 admin.goto(edit)
 expect(admin.get_by_text("Profile research gaps",exact=True)).to_be_visible()
 data=[{"category":"account","field":"Minimum deposit","value":"Not recorded","entity":"Isolated fixture entity A","jurisdiction":"Fixture A","account":"Standard","source":"https://www.icmarkets.eu/en/trading-accounts/overview","checkedOn":datetime.now(timezone.utc).date().isoformat(),"status":"unverified","restrictions":"Synthetic acceptance only, no broker claim"},{"category":"account","field":"Minimum deposit","value":"Not recorded","entity":"Isolated fixture entity B","jurisdiction":"Fixture B","account":"Raw","source":"https://www.icmarkets.eu/en/trading-accounts/overview","checkedOn":datetime.now(timezone.utc).date().isoformat(),"status":"unverified","restrictions":"Synthetic acceptance only, no broker claim"}]
 admin.locator("#f-profile_facts").fill(json.dumps(data))
 admin.locator("#f-website_url").fill("https://www.icmarkets.eu/en/")
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("status").filter(has_text="Saved.")).to_be_visible(timeout=15000)
 assert json.loads(sql("select profile_facts::text from brokers where id='"+broker_id+"'"))==data
 admin.reload()
 assert json.loads(admin.locator("#f-profile_facts").input_value())==data
 page.goto("http://localhost:3100/brokers/"+slug)
 cards=page.locator("#broker-profile-facts article")
 expect(cards.get_by_text("Isolated fixture entity A · Fixture A",exact=True)).to_be_visible()
 expect(cards.get_by_text("Isolated fixture entity B · Fixture B",exact=True)).to_be_visible()
 expect(cards.get_by_text("Value not established",exact=True)).to_have_count(2)
 coverage=page.locator("#broker-field-coverage")
 coverage.locator("summary").click()
 expect(coverage.locator('[data-field-state="Verified"]')).to_have_count(0)
 expect(coverage.locator('[data-field-state="Not publicly disclosed"]')).to_have_count(0)
 expect(coverage.locator('[data-field-state="Not applicable"]')).to_have_count(0)
 expect(coverage.locator('[data-field-state="Under review"]').filter(has_text="Minimum deposit")).to_have_count(2)
 admin.locator("#f-website_url").fill("https://example.com/")
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("alert").filter(has_text="Broker website must")).to_be_visible(timeout=15000)
 assert sql("select website_url from brokers where id='"+broker_id+"'")=="https://www.icmarkets.eu/en/"
 admin.reload()
 admin.locator("#f-profile_facts").fill(json.dumps([{**data[0],"private_note":"must never publish"}]))
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("alert").filter(has_text="Invalid profile evidence")).to_be_visible(timeout=15000)
 assert json.loads(sql("select profile_facts::text from brokers where id='"+broker_id+"'"))==data
 admin.reload()
 admin.locator("#f-status").select_option("archived")
 admin.get_by_role("button",name="Save",exact=True).click()
 expect(admin.get_by_role("status").filter(has_text="Saved.")).to_be_visible(timeout=15000)
 assert page.goto("http://localhost:3100/brokers/"+slug).status==404
 assert sql("select status from brokers where id='"+broker_id+"'")=="archived"
 for width in (390,1440):
  page.set_viewport_size({"width":width,"height":900})
  page.goto("http://localhost:3100/brokers/saxo")
  logo=page.get_by_role("img",name="Saxo logo",exact=True).first
  expect(logo).to_be_visible()
  logo.evaluate("el=>el.decode()")
  assert logo.evaluate("el=>el.naturalWidth>0 && el.naturalHeight>0")
  assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1")
  page.screenshot(path=str(out/f"saxo-official-logo-{width}.png"),full_page=True,animations="disabled")
 print("PASS Saxo exact press-kit asset mapping, byte integrity, desktop and mobile decode")
 for width in (390,1440):
  page.set_viewport_size({"width":width,"height":900})
  page.goto("http://localhost:3100/brokers/xtb")
  logo=page.get_by_role("img",name="XTB logo",exact=True).first
  expect(logo).to_be_visible()
  logo.evaluate("el=>el.decode()")
  assert logo.evaluate("el=>el.naturalWidth>0 && el.naturalHeight>0")
  assert page.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1")
  page.screenshot(path=str(out/f"xtb-official-logo-{width}.png"),full_page=True,animations="disabled")
 print("PASS XTB exact press-office asset mapping, integrity and responsive decode")

 # Premium public directory: actual inventory, scoped data, keyboard controls and responsive grid.
 for width,columns in [(1600,4),(1024,3),(768,2),(390,1)]:
  directory_page=browser.new_context(viewport={"width":width,"height":900}).new_page()
  directory_page.goto("http://localhost:3100/brokers")
  expect(directory_page.locator("[data-premium-broker-directory]")).to_be_visible()
  cards=directory_page.locator("[data-broker-card]")
  assert cards.count()>0
  assert cards.first.evaluate("(el)=>getComputedStyle(el.parentElement).gridTemplateColumns.split(' ').length")==columns
  assert directory_page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
  expect(cards.first.get_by_role("link",name="View profile")).to_be_visible()
  expect(cards.first.get_by_role("checkbox")).to_be_visible()
  assert "1,250+" not in directory_page.locator("[data-premium-broker-directory]").inner_text()
  directory_page.screenshot(path=str(out/f"premium-broker-directory-{width}.png"),full_page=False,animations="disabled")
  if width==1600:
   choices=directory_page.locator('[data-broker-card] input[type="checkbox"]:not(:disabled)')
   assert choices.count()>=4
   for i in range(4): choices.nth(i).click()
   expect(directory_page.locator("[data-compare-submit]")).to_have_text("Compare selected (3)")
   assert not choices.nth(3).is_checked()
   directory_page.locator("[data-compare-submit]").click()
   expect(directory_page.get_by_role("region",name="Broker comparison")).to_be_visible()
   directory_page.goto("http://localhost:3100/brokers?q=__no_matching_broker_fixture__")
   expect(directory_page.get_by_text("No matching brokers.",exact=False)).to_be_visible()
  directory_page.close()

 browser.close()
print("PASS actual 100-record structured evidence persistence and public profile routes, 21 responsive checks, admin edit and member denial")
