"""Observe existing CySEC and CMA rows only. No database writes.
Fresh response dates alone do not prove current legal status: examine direct detail,
current licensed category, former register, restrictions, scope and domain evidence.
"""
import json,re,os
from concurrent.futures import ThreadPoolExecutor
from regulator_direct_check import fetch,HOSTS

HOSTS.add("licensees.cma.or.ke")
CY=[["admirals","Admirals Europe Ltd","201/13","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37716"],["colmex-pro","Colmex Pro Ltd","123/10","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37695/"],["errante","Notely Trading Ltd","383/20","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86468/"],["etoro","Etoro (Europe) Ltd","109/10","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/"],["finpros","Finquotes Financial (Cyprus) Ltd","418/22","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/94428/"],["fortrade","Fortrade Cyprus Ltd","385/20","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86639/"],["fxglobe","FXGLOBE Ltd","205/13","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37672/"],["fxopen","FXOpen EU Ltd","194/13","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37576/"],["gbe-brokers","GBE Brokers Ltd","240/14","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40644/"],["go-markets","GO Markets Ltd","322/17","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42449/"],["iforex","ICFD Ltd","143/11","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37660/"],["ingot-brokers","Ingot Brokers Europe Ltd","462/25","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/101696/"],["key-to-trading","Kleis EU Ltd","436/23","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/95736/"],["lirunex","Lirunex Ltd","338/17","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/44669/"],["naga","Naga Markets Europe Ltd","204/13","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37704/"],["oexn","OEXN Limited","423/22","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/93856/"],["squaredfinancial","Squared Financial (CY) Ltd","329/17","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/"],["xtrend","Rynat Trading Ltd","303/16","https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80163/"]]
CURRENT="https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/?categories=licenced"
FORMER="https://www.cysec.gov.cy/en-GB/entities/investment-firms/former-investment-firms-cypriot/"
DOMAIN="https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/"
def license_label(t,n):
    # Preserve any explicit status flags, not merely a numeric substring.
    m=re.search(r"\bLicence Number\s*:\s*"+re.escape(n)+r"\b\s*(.{0,250}?)(?=\bLicence Date\b)",t,re.I)
    return m.group(1).strip() if m else None
def context(t,e,n):
    m=re.search(re.escape(e)+r"(?:\s*\(ex[^)]*\))?\s+Licence Number\s*:\s*"+re.escape(n)+r"\b\s*(.{0,250}?)(?=\bLicence Date\b)",t,re.I)
    return m.group(0)[:350] if m else None
def domain_list(t,e):
    token=r"(?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/[a-z0-9_./-]*)?"
    m=re.search(re.escape(e)+r"(?:\s*\(ex[^)]*\))?\s+("+token+r"(?:\s*[,;]\s*"+token+r")*)",t,re.I)
    return m.group(1).strip() if m else None
def observe(row,current,former,domains):
    slug,e,n,url=row
    d,t=fetch(url)
    # The official page title carries the exact company heading; the numeric
    # identity remains separately checked in the detail licence label.
    ident=bool(re.search(r"(?:^|\|\s*)"+re.escape(e)+r"(?:\s*\(ex[^)]*\))?\s*$",d.get("pageTitle",""),re.I))
    flag=license_label(t,n)
    listing=context(current[1],e,n)
    former_match=bool(re.search(r"\bLicence Number\s*:\s*"+re.escape(n)+r"\b",former[1],re.I))
    m=re.search(r"\bInvestment Services\s+(.{1,2500}?)\bAncillary Services\b",t,re.I)
    dm=re.search(r"\bApproved Domains\s+(.{1,500}?)\bInvestment Services\b",t,re.I)
    scope=m.group(1).strip() if m else ""
    detail_domains=dm.group(1).strip() if dm else ""
    list_domains=domain_list(domains[1],e)
    explicit_flag=bool(flag) or bool(listing and re.search(r"renunciation|suspend|withdraw|revok",listing,re.I))
    result="unresolved"
    if d["fresh"] and ident and flag is not None and explicit_flag:result="restriction_observed_review_required"
    elif all(x[0]["fresh"] for x in (current,former,domains)) and d["fresh"] and ident and flag=="" and listing and not former_match and scope and detail_domains and list_domains:
        result="listed_unflagged_review_required"
    return dict(slug=slug,entity=e,licence=n,detail=d,identityMatched=ident,detailFlag=flag,currentListRow=listing,formerLicenceMatch=former_match,activityScope=scope,detailDomains=detail_domains,listedDomains=list_domains,result=result)
def cma():
    index=fetch("https://licensees.cma.or.ke/")
    full=fetch("https://licensees.cma.or.ke/licenses/5/")
    detail=fetch("https://licensees.cma.or.ke/licenses/5/?q=262")
    exact=r"\bAva Trade Kenya Limited\s+P\.?\s*O\.?\s*Box 66217\s*[-–]?\s*00800\s+NAIROBI\s+262\b"
    # A linked category is established by the official site navigation; its exact
    # URL is independently checked in the source review, not inferred from name.
    scope=bool(re.search(r"NON-DEALING ONLINE FOREIGN EXCHANGE BROKER",index[1],re.I))
    matches=[bool(re.search(exact,x[1],re.I)) for x in (full,detail)]
    return dict(slug="avatrade",entity="Ava Trade Kenya Limited",licence="262",observations=[x[0] for x in (index,full,detail)],categoryMatched=scope,exactRowsMatched=matches,scope="Non-dealing online foreign exchange broker category",domains="Not displayed in the reviewed licence row",result="current_observation_review_required" if scope and all(matches) and all(x[0]["fresh"] for x in (index,full,detail)) else "unresolved")
if __name__=="__main__":
    if os.environ.get("FX_REGULATOR_LIVE_CHECK")!="1":raise SystemExit("Explicit live review required")
    current,former,domains=[fetch(u) for u in (CURRENT,FORMER,DOMAIN)]
    print(json.dumps(dict(current=current[0],former=former[0],domains=domains[0],datedDownloadWarning="Excel download label is May 2026, not a current status assertion. Review HTML separately.")),flush=True)
    with ThreadPoolExecutor(max_workers=2) as pool:
        rows=list(pool.map(lambda row:observe(row,current,former,domains),CY))
    # CMA already reviewed in the prior direct run; no repeated provider investigation.
    for row in rows:print(json.dumps(row,ensure_ascii=False),flush=True)
    print(json.dumps(dict(checked=len(rows),reviewCandidates=sum(r["result"]!="unresolved" for r in rows),verifiedAuthorizationsPublished=0)))
    if any(r["result"]=="unresolved" for r in rows):raise SystemExit(1)
