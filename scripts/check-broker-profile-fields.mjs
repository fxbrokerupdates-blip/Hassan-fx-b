// Read-only checkpoint 2.2 field-level acceptance triage. No database writes, no automatic verification.
import fs from "node:fs";
import {createHash} from "node:crypto";
import {pathToFileURL} from "node:url";
import {resolve} from "node:path";
export function audit(rows,asOf,approvals=[],verifyLogo=localLogo){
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
 const duplicateSlugs=new Set(approvals.filter((a,i)=>approvals.findIndex(b=>b.slug===a.slug)!==i).map(a=>a.slug));
 for(const entry of result){
  const row=rows.find(x=>x.slug===entry.slug);
  const approval=approvals.find(x=>x.slug===entry.slug);
  entry.approvalIssues=validateApproval(row,entry,approval,asOf,verifyLogo);
  if(duplicateSlugs.has(entry.slug))entry.approvalIssues.push("duplicate approval");
  entry.accepted=entry.approvalIssues.length===0;
  entry.manualReviewRequired=!entry.accepted;
 }
 return {asOf,profiles:result.length,fullyAccepted:result.filter(r=>r.accepted).length,warning:"Acceptance requires a manual review record, exact snapshot, complete scoped coverage, approved logo or explicitly accepted text-only rendering, and actual acceptance evidence. No cross-entity or cross-account promotion.",gapCounts:Object.fromEntries([...new Set(result.flatMap(r=>r.missingOrUnresolved))].sort().map(k=>[k,result.filter(r=>r.missingOrUnresolved.includes(k)).length])),rows:result};
}

export function snapshotHash(row){
 const {slug,name,website_url,logo,dated,research,logo_url,verified_at,profile}=row;
 return createHash("sha256").update(JSON.stringify({slug,name,website_url,logo,dated,research,logo_url,verified_at,profile})).digest("hex");
}
const sha=/^[a-f0-9]{64}$/;
const fresh=(date,asOf)=>{
 if(typeof date!=="string"||! /^\d{4}-\d{2}-\d{2}$/.test(date))return false;
 const time=Date.parse(date),age=Date.parse(asOf)-time;
 return Number.isFinite(age)&&age>=0&&age<=90*86400000;
};
function officialUrl(value){
 try{const u=new URL(value);return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&!u.hash&&u.hostname.includes(".")&&!/(?:^|\.)(?:example\.(?:com|net|org)|localhost|invalid|test|local)$/.test(u.hostname);}catch{return false;}
}
function localLogo(approval,row){
 try{
  const path=row.logo_url;
  if(!/^\/images\/[a-zA-Z0-9/_\-.]+\.(?:png|jpg|jpeg|webp)$/.test(path??"")||path.split("/").includes("..")||path!==approval.logo.path)return false;
  const buf=fs.readFileSync(new URL("../public"+path,import.meta.url));
  return buf.length>0&&createHash("sha256").update(buf).digest("hex")===approval.logo.sha256;
 }catch{return false;}
}
export function validateApproval(row,coverage,a,asOf,verifyLogo=localLogo){
 const issues=[];
 // A text-only release is explicit, not an implicit exception for missing artwork.
 const textOnly=a?.publicationMode==="text_only"&&a.logo===null&&row.logo===false&&row.logo_url===null&&a.acceptance?.textPlaceholderVerified===true;
 if(coverage.missingOrUnresolved.some(field=>field!=="Logo"||!textOnly))issues.push("required field coverage incomplete");
 if(!a)return [...issues,"manual approval absent"];
 if(a.decision!=="approved"||typeof a.reviewer!=="string"||a.reviewer.trim().length<3||!fresh(a.reviewedOn,asOf))issues.push("reviewer/date/decision invalid");
 if(a.snapshotSha256!==snapshotHash(row))issues.push("profile snapshot changed");
 if(!officialUrl(row.website_url)||row.research?.url!==row.website_url)issues.push("official website mapping incomplete");
 if(row.dated!==true||row.verified_at!==a.reviewedOn)issues.push("final verification date missing or mismatched");
 const facts=row.research?.facts??[];
 if(!Array.isArray(a.scopes)||!a.scopes.length||a.scopes.length!==coverage.scopes.length)issues.push("all entity scopes must be explicitly reviewed");
 const keys=new Set();
 for(const scope of Array.isArray(a.scopes)?a.scopes:[]){
  const key=JSON.stringify([scope.entity,scope.jurisdiction]);
  const c=coverage.scopes.find(x=>x.entity===scope.entity&&x.jurisdiction===scope.jurisdiction);
  if(!c||keys.has(key)||scope.entityRosterConfirmed!==true||scope.accountRosterConfirmed!==true||scope.conditionsReviewed!==true||scope.restrictionsReviewed!==true||!officialUrl(scope.entitySource)||!officialUrl(scope.accountSource)||!facts.some(f=>f.entity===scope.entity&&f.jurisdiction===scope.jurisdiction&&f.source===scope.entitySource&&f.status==="source_disclosure")||!facts.some(f=>f.entity===scope.entity&&f.jurisdiction===scope.jurisdiction&&f.field==="Account types"&&f.source===scope.accountSource&&f.status==="source_disclosure"))issues.push("incomplete scope review");
  keys.add(key);
  if(!Array.isArray(scope.accounts)||!c||JSON.stringify([...scope.accounts].sort())!==JSON.stringify(c.accounts.map(x=>x.account).sort()))issues.push("reviewed account roster mismatch");
 }
 if(facts.some(f=>f.status==="conflicting"||f.status==="unverified"||!officialUrl(f.source)||!fresh(f.checkedOn,a.reviewedOn)))issues.push("unresolved or stale evidence");
 if(a.publicationMode==="text_only"){if(!textOnly)issues.push("text-only publication snapshot or acceptance invalid");}
 else if(!a.logo||!officialUrl(a.logo.source)||!sha.test(a.logo.sha256??"")||a.logo.approved!==true||!verifyLogo(a,row))issues.push("approved logo bytes/source missing");
 if(!a.acceptance||!Number.isSafeInteger(a.acceptance.runId)||a.acceptance.runId<=0||!sha.test(a.acceptance.snapshotSha256??"")||a.acceptance.snapshotSha256!==a.snapshotSha256||a.acceptance.databasePersistence!==true||a.acceptance.publicDisplay!==true||a.acceptance.adminControls!==true)issues.push("exact actual acceptance evidence missing");
 return [...new Set(issues)];
}
if(process.argv[1]&&import.meta.url===pathToFileURL(resolve(process.argv[1])).href){
 const date=process.argv[2]??new Date().toISOString().slice(0,10);
 if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date)))throw Error("Expected YYYY-MM-DD");
 const rows=JSON.parse(fs.readFileSync(new URL("../research/broker-profile-inventory-2026-12-04.json",import.meta.url),"utf8"));
 const approvals=JSON.parse(fs.readFileSync(new URL("../research/broker-profile-approvals.json",import.meta.url),"utf8"));
 if(rows.length!==100||new Set(rows.map(r=>r.slug)).size!==100||!Array.isArray(approvals))throw Error("Expected 100 unique profiles and an approval list");
 if(approvals.some(a=>!rows.some(r=>r.slug===a.slug)))throw Error("Unknown approved profile");
 const report=audit(rows,date,approvals);
 if(process.argv[3]){const row=report.rows.find(r=>r.slug===process.argv[3]);if(!row)throw Error("Unknown broker");console.log(JSON.stringify(row,null,2));}else console.log(JSON.stringify(report,null,2));
 if(approvals.some(a=>!report.rows.find(r=>r.slug===a.slug)?.accepted))process.exitCode=1;
}
