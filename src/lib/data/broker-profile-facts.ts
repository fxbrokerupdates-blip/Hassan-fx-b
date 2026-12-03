import {isPublicOfferEvidence} from "./broker-promotion-rules";
export const PROFILE_CATEGORIES=["overview","account","platform","instrument","payment","support","restriction"] as const;
export type ProfileFact={category:typeof PROFILE_CATEGORIES[number];field:string;value:string;entity:string;jurisdiction:string;account?:string;source:string;checkedOn:string;status:"source_disclosure"|"historical"|"conflicting"|"unverified";restrictions:string};
export function profileFacts(value:unknown,now=new Date()):ProfileFact[]|null{
 if(!Array.isArray(value)||value.length>150)return null;
 const seen=new Set<string>();const result:ProfileFact[]=[];
 for(const v of value){
  if(!v||typeof v!=="object"||Array.isArray(v))return null;
  const x=v as Record<string,unknown>;
  if(Object.keys(x).some(k=>!["category","field","value","entity","jurisdiction","account","source","checkedOn","status","restrictions"].includes(k)))return null;
  if(!PROFILE_CATEGORIES.includes(x.category as ProfileFact["category"])||!["source_disclosure","historical","conflicting","unverified"].includes(String(x.status)))return null;
  for(const k of ["field","value","entity","jurisdiction","source","checkedOn","restrictions"]){
   if(typeof x[k]!=="string"||!(x[k] as string).trim()||(x[k] as string).length>(k==="source"?2048:500))return null;
  }
  if(x.account!==undefined&&(typeof x.account!=="string"||!x.account.trim()||x.account.length>150))return null;
  if(x.category==="account"&&(!x.account||String(x.entity).trim()==="Not established"||String(x.jurisdiction).trim()==="Not established"))return null;
  if(!isPublicOfferEvidence(String(x.source))||!/^\d{4}-\d{2}-\d{2}$/.test(String(x.checkedOn)))return null;
  const date=new Date(String(x.checkedOn)+"T00:00:00Z");if(!Number.isFinite(date.getTime())||date>now||date.toISOString().slice(0,10)!==x.checkedOn)return null;
  const key=[x.category,x.entity,x.jurisdiction,x.account??"",x.field,x.source].map(s=>String(s).trim().toLowerCase()).join("|");if(seen.has(key))return null;seen.add(key);
  result.push(x as ProfileFact);
 }
 return result;
}
export function evidenceLabel(f:ProfileFact,now=new Date()){
 if(f.status==="conflicting")return "Conflicting evidence — not established";
 if(f.status==="unverified")return "Unverified — not established";
 if(f.status==="historical"||now.getTime()-Date.parse(f.checkedOn)>90*86400000)return "Historical disclosure — recheck required";
 return "Broker disclosure — not independent verification";
}
export function profileGaps(row:Record<string,unknown>,now=new Date()){
 const missing:string[]=[];const populated=(x:unknown)=>Array.isArray(x)?x.length>0:typeof x==="string"?!!x.trim():x!=null;
 for(const [key,label] of [["website_url","Official website"],["logo_url","Logo"],["short_description","Description"],["account_types","Account names"],["platforms","Platforms"],["instruments","Instruments"],["payment_methods","Payment methods"],["last_verified_at","Profile check date"]])if(!populated(row[key]))missing.push(label);
 const facts=profileFacts(row.profile_facts??[],now)??[];
 for(const category of PROFILE_CATEGORIES)if(!facts.some(f=>f.category===category&&f.status==="source_disclosure"&&f.entity!=="Not established"&&f.jurisdiction!=="Not established"&&now.getTime()-Date.parse(f.checkedOn)<=90*86400000))missing.push("Current scoped "+category+" evidence");
 return {missing,stale:facts.filter(f=>evidenceLabel(f,now).startsWith("Historical")).length,conflicting:facts.filter(f=>f.status==="conflicting").length,unresolvedEntity:facts.filter(f=>f.entity==="Not established"||f.jurisdiction==="Not established").length};
}
