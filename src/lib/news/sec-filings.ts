/** SEC public filing metadata only, not scraped corporate articles or market data.
 * Source identity is explicitly mapped to the listed parent, not its regulated subsidiaries.
 */
export const SEC_BROKER={
 cik:"0001381197",issuer:"Interactive Brokers Group, Inc.",slug:"interactive-brokers",brand:"Interactive Brokers",
 feed:"https://data.sec.gov/submissions/CIK0001381197.json",
} as const;
type FilingItem={title:string;link:string;publishedAt:string;summary:string;author?:string};
export function isSecBrokerFeed(raw:string):boolean{return raw===SEC_BROKER.feed;}
export function secBrokerMapping(b:{slug:string;name:string;is_sample:boolean;status:string}|null):boolean{
 return !!b&&b.slug===SEC_BROKER.slug&&b.name.trim().toLowerCase()===SEC_BROKER.brand.toLowerCase()&&b.is_sample===false&&b.status==="active";
}
export function secContactUserAgent(email:string|undefined):string|null{
 if(!email||email.length>254||! /^[A-Za-z0-9.!#$%&'*+/=?^_{}|~-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$/.test(email))return null;
 return "FX Broker Updates "+email;
}
export function parseSecBrokerFilings(body:string,now=new Date()):FilingItem[]{
 const data=JSON.parse(body) as {cik?:unknown;name?:unknown;filings?:{recent?:Record<string,unknown>}};
 if(String(data.cik).replace(/^0+/,"")!==SEC_BROKER.cik.replace(/^0+/,"")||typeof data.name!=="string"||data.name.toLowerCase().replace(/[^a-z0-9]/g,"")!==SEC_BROKER.issuer.toLowerCase().replace(/[^a-z0-9]/g,""))throw new Error("SEC issuer identity mismatch");
 const r=data.filings?.recent;
 if(!r)throw new Error("SEC recent filings missing");
 const fields=["accessionNumber","form","acceptanceDateTime","filingDate"] as const;
 if(fields.some(k=>!Array.isArray(r[k])))throw new Error("Invalid SEC filing arrays");
 const [accessions,forms,accepted,dates]=fields.map(k=>r[k] as unknown[]);
 if([forms,accepted,dates].some(v=>v.length!==accessions.length))throw new Error("Misaligned SEC filing arrays");
 const rows:FilingItem[]=[],seen=new Set<string>();
 for(let i=0;i<Math.min(accessions.length,1000);i++){
  const accession=accessions[i],form=forms[i],timestamp=accepted[i],date=dates[i];
  if(typeof accession!=="string"||!/^\d{10}-\d{2}-\d{6}$/.test(accession)||seen.has(accession)||typeof form!=="string"||!["8-K","10-K","10-Q","8-K/A","10-K/A","10-Q/A"].includes(form))continue;
  if(typeof date!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(date)||typeof timestamp!=="string"||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(timestamp))continue;
  const ms=Date.parse(timestamp),day=Date.parse(date+"T00:00:00Z");
  if(!Number.isFinite(ms)||!Number.isFinite(day)||new Date(day).toISOString().slice(0,10)!==date||ms>now.getTime()||now.getTime()-ms>30*86400000)continue;
  seen.add(accession);
  rows.push({title:SEC_BROKER.issuer+" filed Form "+form+" ("+accession+")",link:"https://www.sec.gov/Archives/edgar/data/1381197/"+accession.replaceAll("-","")+"/"+accession+"-index.htm",publishedAt:new Date(ms).toISOString(),summary:"SEC EDGAR records a "+form+" filing dated "+date+" by the listed parent company. Read the original filing for details. This is not a regulatory licence or trading recommendation."});
 }
 return rows.sort((a,b)=>b.publishedAt.localeCompare(a.publishedAt)).slice(0,20);
}
