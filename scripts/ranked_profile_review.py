"""Focused profile source retrieval for ranked candidates; no approval or DB writes."""
import json,re,time
from regulator_direct_check import fetch,HOSTS
from urllib.parse import urlsplit
ROWS={
 "lirunex":["https://lxprime.eu/account-types/","https://lxprime.eu/faq/","https://lxprime.eu/deposits-withdrawals/","https://lxprime.eu/regulation/","https://lxprime.eu/retail-clients/","https://lxprime.eu/professional-clients/","https://lirunex.eu/account-types/"],
 "ic-markets":["https://www.icmarkets.eu/en/help-resources/faqs","https://www.icmarkets.eu/en/range-of-markets/","https://icmarkets.com.au/en/trading-accounts/overview"],
 "capital-com":["https://capital.com/en-eu/about-us/payments-and-withdrawals","https://capital.com/en-eu/ways-to-trade/fees-and-charges","https://capital.com/en-eu/about-us/how-capital-makes-money"],
 "capex":["https://capex.com/en","https://capex.com/en/account-types"],
}
TERMS=["minimum deposit","minimum opening","LX Standard","LX Prime","LX Pro","Commission Per Lot","Default Leverage","Maximum Leverage","1:50","1:25","trading platform","MetaTrader","regional restrictions","withdraw","payment method","Kleis","LIRUNEX LIMITED","Capital Com SV Investments","Key Way Investments","no minimum","EUR 200","200 USD"]
for slug,urls in ROWS.items():
 HOSTS.update({urlsplit(u).hostname for u in urls})
 for url in urls:
  d,t=fetch(url+"?profile_review=20261205")
  excerpts={}
  for term in TERMS:
   m=re.search(re.escape(term),t,re.I)
   if m:excerpts[term]=t[max(0,m.start()-20):m.start()+min(len(t)-m.start(),950 if term in ("LX Prime","LX Pro","Default Leverage","Maximum Leverage") else 380)]
  print(json.dumps(dict(slug=slug,observation=d,excerpts=excerpts),ensure_ascii=False),flush=True)
  time.sleep(.4)
