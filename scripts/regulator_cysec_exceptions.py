"""Focused read-only follow-up for the five original CySEC parsing exceptions."""
import json,re,os,time
from regulator_existing_cysec_cma import CURRENT,FORMER,DOMAIN
from regulator_original_cysec import ROWS
from regulator_direct_check import fetch
WANTED={"forex-com","fxgt","libertex","plus500","thinkmarkets"}
TOKEN=r"(?:https?://)?(?:www\.)?[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}(?:/[a-z0-9_./%~-]*)?"
def domain_tokens(s):
 return sorted(set(re.findall(TOKEN,s,re.I)))
def exact_row(t,name,num):
 return re.search(re.escape(name)+r"(?:\s+\(ex[^)]*\)\.?)?\s+Licence Number\s*:\s*"+re.escape(num)+r"\s*(.*?)Licence Date\s*:",t,re.I)
if __name__=="__main__":
 if os.environ.get("FX_REGULATOR_LIVE_CHECK")!="1":raise SystemExit("Explicit live review required")
 current,former,domains=[fetch(u) for u in (CURRENT,FORMER,DOMAIN)]
 print(json.dumps(dict(current=current[0],former=former[0],domains=domains[0])),flush=True)
 for slug,name,num,url in ROWS:
  if slug not in WANTED:continue
  meta,t=fetch(url)
  title=meta.get("pageTitle","").split(" | ")[-1]
  identity=bool(re.fullmatch(re.escape(name)+r"(?:\s+\(ex[^)]*\)\.?)?",title,re.I))
  d=exact_row(t,name,num)
  if not d: d=re.search(r"Licence Number\s*:\s*"+re.escape(num)+r"\s*(.*?)Licence Date\s*:",t,re.I)
  c=exact_row(current[1],name,num)
  old=bool(re.search(r"(?<!\d)"+re.escape(num)+r"(?!\d)",former[1]))
  post=t[d.end():] if d else ""
  dm=re.search(r"Approved Domains\s+(.*?)\s+Investment Services\s+1\s+2\s+3",post,re.I)
  sc=re.search(r"Investment Services\s+1\s+2\s+3\s+4\s+5\s+6\s+7\s+8\s+9\s+10\s+11\s+(.*?)\s+Ancillary Services",post,re.I)
  row=re.search(re.escape(name)+r"(?:\s+\(ex[^)]*\)\.?)?\s+((?:"+TOKEN+r"[\s;,]*)+)",domains[1],re.I)
  a=domain_tokens(dm.group(1)) if dm else []
  b=domain_tokens(row.group(1)) if row else []
  print(json.dumps(dict(slug=slug,entity=name,licence=num,detail=meta,identityMatched=identity,detailFlag=d.group(1).strip() if d else None,currentListFlag=c.group(1).strip() if c else None,currentListRow=c.group(0) if c else None,formerLicenceMatch=old,activityScope=sc.group(1) if sc else "",detailDomains=a,listedDomains=b,domainExact=bool(a and a==b)),ensure_ascii=False),flush=True)
  time.sleep(.6)
