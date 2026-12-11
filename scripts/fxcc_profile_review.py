"""Whole-profile direct source review, scoped to FXCC's Cyprus entity. No data writes."""
import json,re,time
from regulator_direct_check import fetch,HOSTS
HOSTS.add("www.fxcc.eu")
root="https://www.fxcc.eu/"
pages=["account-types","trading-conditions","funding-an-account","products","contact-us","regulation","terms-and-conditions","open-ecn-account","xl-account-special-terms-and-conditions"]
terms=["ECN XL","ECN Standard","ECN Advanced","Minimum Deposit","Commission","Spread","Leverage","Trading Platform","MetaTrader","Credit Card","Bank Wire","Skrill","Neteller","Withdrawal","FX Central Clearing Ltd","Regional Restrictions","RESTRICTED REGIONS","Trading Products","24 hours","US Dollars"]
for page in pages:
 d,t=fetch(root+page)
 result={}
 for term in terms:
  m=re.search(re.escape(term),t,re.I)
  if m:result[term]=t[max(0,m.start()-20):m.start()+min(1000,len(t)-m.start())]
 print(json.dumps({"slug":"fxcc","page":page,"observation":d,"excerpts":result},ensure_ascii=False),flush=True)
 time.sleep(.4)
