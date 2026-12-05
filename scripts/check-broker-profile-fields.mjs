// Read-only checkpoint 2.2 field-level acceptance triage. No database writes, no automatic verification.
import fs from "node:fs";
function audit(rows,asOf){
 const fields={
 "Legal entity":["Exact legal entity","Australian contracting entity","Australian entity disclosure","SVG entity disclosure","Website operator disclosure","Cyprus entity disclosure","New Zealand company disclosure","EU legal entity disclosure","Entity and disclosed licence","Broker-disclosed identity","Australian entity","Non-Australian entity","Website operator","EU entity disclosure","Vanuatu entity disclosure"],
 "Account types":["Account types"],
 "Minimum deposit":["Minimum deposit","Starting deposit","Minimum opening deposit","Minimum account deposit","Opening minimum","Initial deposit","ECN minimum deposit","Minimum net deposit"],
 "Spreads":["Indicative starting spread","Spread","FX spread model","EUR/USD dated spread sample","Spread and commission","Account name and spread model"],
 "Commission":["FX commission","Forex commissions","Commission","Commission model","Platform-specific FX commission","Spread and commission"],
 "Leverage":["Maximum retail leverage","Maximum advertised leverage","Advertised maximum leverage","Retail leverage","Maximum leverage"],
 "Trading platforms":["Account platform availability","Platform and base currency","Platforms","Platform","Trading platforms","Account platforms"],
 "Instruments":["Instrument categories","CFD categories","Published product","Forex product coverage","Published market menu","Published instrument examples","Published product categories"],
 "Deposit methods":["Deposit methods","Funding methods","Published funding methods","Published funding options","Funding options"],
 "Withdrawal methods":["Withdrawal methods"],
 "Regional restrictions":["Regional restrictions","Regional availability","Regional and client-class eligibility","Regional scope","Intended clients","Residency scope","Published residence scope","Website solicitation restrictions","UK website audience restriction","Regional website audience","International site audience","Product eligibility"],
 "Support":["Support channels"]
 };
 const accountFields=["Minimum deposit","Spreads","Commission","Leverage","Trading platforms"];
 const invalidJur=new Set(["Not established","Multiple jurisdictions","International Markets page","International site","Malaysia-targeted international page","United Kingdom (restriction)"]);
 const candidate=f=>{let d=Date.parse(f.checkedOn);let age=Date.parse(asOf)-d;return f.status==="source_disclosure"&&/^https:\/\//.test(f.source??"")&&typeof f.value==="string"&&f.value.trim()!==""&&Number.isFinite(age)&&age>=0&&age<=90*86400000};
 const status=(fs,field)=>{
  let matching=fs.filter(f=>fields[field].includes(f.field));
  if(matching.some(f=>f.status==="conflicting"))return "conflicting";
  if(matching.some(candidate))return "source candidate";
  if(matching.some(f=>f.status==="historical"))return "historical";
  if(matching.length)return "unverified";
  return "missing";
 };
 const result=rows.map(row=>{
  let facts=row.research?.facts??[],groups=new Map(),unscoped=[];
  for(const f of facts){if(!f.entity||f.entity==="Not established"||f.entity.includes(" / ")||!f.jurisdiction||invalidJur.has(f.jurisdiction)){unscoped.push(f.field);continue}
   let k=JSON.stringify([f.entity,f.jurisdiction]);if(!groups.has(k))groups.set(k,[]);groups.get(k).push(f);
  }
  let scopes=[...groups].map(([key,fs])=>{
   const [entity,jurisdiction]=JSON.parse(key);
   let shared={};for(let k of Object.keys(fields).filter(k=>!accountFields.includes(k)))shared[k]=status(fs.filter(f=>!f.account),k);
   // Named accounts are not a complete menu. Only explicit, semicolon-delimited roster evidence is considered.
   const menus=fs.filter(f=>!f.account&&f.field==="Account types"&&candidate(f));
   let accounts=new Set(fs.filter(f=>f.account).map(f=>f.account));
   for(let f of menus)for(let a of f.value.split(";").map(s=>s.trim()).filter(Boolean))accounts.add(a);
   let details=[...accounts].map(account=>({account,fields:Object.fromEntries(accountFields.map(k=>[k,status(fs.filter(f=>f.account===account),k)]))}));
   if(!menus.length)shared["Account types"]="missing complete menu";
   const conflicts=fs.filter(f=>f.status==="conflicting").map(f=>({account:f.account??null,field:f.field,source:f.source}));
   return {entity,jurisdiction,shared,accounts:details,accountRosterNeedsReview:!menus.length||!details.length,conflicts};
  });
  let missing=new Set();
  if(!scopes.length)for(let k of Object.keys(fields))missing.add(k);
  for(let s of scopes){
   for(let [k,v] of Object.entries(s.shared))if(v!=="source candidate")missing.add(k);
   if(!s.accounts.length||s.accountRosterNeedsReview)for(let k of accountFields)missing.add(k);
   for(let a of s.accounts)for(let [k,v] of Object.entries(a.fields))if(v!=="source candidate")missing.add(k);
  }
  // Candidate coverage is not signoff. Unscoped facts cannot establish contracting entity.
  if(unscoped.length)missing.add("Legal entity");
  if(!row.website_url)missing.add("Website");
  if(!row.logo)missing.add("Logo");
  if(!row.dated)missing.add("Profile verification date");
  return {slug:row.slug,missingOrUnresolved:[...missing].sort(),unscopedFields:[...new Set(unscoped)],scopes,manualReviewRequired:true};
 });
 return {asOf,profiles:result.length,fullyAccepted:0,warning:"Candidate coverage only; no automatic acceptance. Field aliases conservative; review combined or differently named evidence manually. No cross-entity or cross-account promotion.",gapCounts:Object.fromEntries([...new Set(result.flatMap(r=>r.missingOrUnresolved))].sort().map(k=>[k,result.filter(r=>r.missingOrUnresolved.includes(k)).length])),rows:result};
}
const date=process.argv[2]??new Date().toISOString().slice(0,10);
if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date)))throw Error("Expected YYYY-MM-DD");
const rows=JSON.parse(fs.readFileSync(new URL("../research/broker-profile-inventory-2026-12-04.json",import.meta.url),"utf8"));
if(rows.length!==100||new Set(rows.map(r=>r.slug)).size!==100)throw Error("Expected the original 100 unique brokers");
const report=audit(rows,date);
if(process.argv[3]){const row=report.rows.find(r=>r.slug===process.argv[3]);if(!row)throw Error("Unknown broker");console.log(JSON.stringify(row,null,2));}else console.log(JSON.stringify(report,null,2));
