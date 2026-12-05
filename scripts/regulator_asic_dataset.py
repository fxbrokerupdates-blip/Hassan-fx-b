"""Official Australian open-data extract. No automatic status promotion."""
import csv,io,json,re,hashlib,datetime
from urllib.request import Request,build_opener,ProxyHandler
from urllib.parse import urlsplit
from regulator_direct_check import freshness,SafeRedirect,HOSTS,now
HOSTS.update({"data.gov.au","www.data.gov.au"})
PACKAGE="https://data.gov.au/data/api/3/action/package_show?id=ab7eddce-84df-4098-bc8f-500d0d9776d1"
NAMES={"acy":"ACY SECURITIES PTY LTD","blueberry":"BLUEBERRY AUSTRALIA PTY LTD","vantage":"VANTAGE GLOBAL PRIME PTY LTD"}
def get(url,limit):
 if urlsplit(url).scheme!="https" or urlsplit(url).hostname not in HOSTS:raise ValueError("Unapproved source")
 with build_opener(ProxyHandler({}),SafeRedirect()).open(Request(url,headers={"User-Agent":"FXBrokerUpdates-RegisterReview/1.0","Cache-Control":"no-cache"}),timeout=35) as res:
  when=now(); b=res.read(limit+1)
  if len(b)>limit:raise ValueError("Bounded response exceeded")
  return b,{"url":res.url,"retrievedAt":when.isoformat(),"responseDate":res.headers.get("Date"),"fresh":freshness(res.headers,when),"sha256":hashlib.sha256(b).hexdigest()}
def norm(s):return re.sub(r"[^A-Z0-9]","",s.upper())
def main():
 body,meta=get(PACKAGE,2_000_000)
 package=json.loads(body)
 if not package.get("success"):raise ValueError("Package lookup unsuccessful")
 p=package["result"]
 resources=[r for r in p["resources"] if r.get("format","").lower()=="csv" and "current" in r.get("name","").lower()]
 print(json.dumps({"package":meta,"publisher":p.get("organization",{}).get("title"),"resources":[{k:r.get(k) for k in ["id","name","format","description","url","last_modified"]} for r in resources]}),flush=True)
 if len(resources)!=1:raise ValueError("Expected one current CSV")
 resource=resources[0]
 data,observation=get(resource["url"],60_000_000)
 # The ASIC extract is pipe-delimited in some editions. Detect from header only.
 content=data.decode("utf-8-sig",errors="strict")
 dialect=csv.Sniffer().sniff(content.splitlines()[0],delimiters=",|\t")
 reader=csv.DictReader(io.StringIO(content),dialect=dialect)
 fields=reader.fieldnames or []
 candidates=[x for x in fields if "NAME" in x.upper() and ("LIC" in x.upper() or "AFS" in x.upper())]
 if not candidates:raise ValueError("No licensee name field")
 matches={k:[] for k in NAMES}
 for row in reader:
  for slug,name in NAMES.items():
   if any(norm(row.get(col) or "")==norm(name) for col in candidates):
    keep={k:v for k,v in row.items() if k and any(s in k.upper() for s in ["NAME","LIC_NUM","LIC_NO","LICENCE","STATUS","ABN","ACN","START","END","AUTHOR","CONDITION","WEBSITE"])}
    # Reject lost surplus fields: the condition column is legally material.
    surplus=row.get(None) or []
    if surplus:
     # Preserve all original condition fragments, without guessing punctuation.
     keep["conditionFragments"]=[row.get("AFS_LIC_CONDITION") or "",*surplus]
    keep["surplusCount"]=len(surplus)
    matches[slug].append(keep)
 print(json.dumps({"dataset":observation,"extractDescription":resource.get("description"),"lastModified":resource.get("last_modified"),"columns":fields,"matches":matches},ensure_ascii=False),flush=True)
if __name__=="__main__":main()
