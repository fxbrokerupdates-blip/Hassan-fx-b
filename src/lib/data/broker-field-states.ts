import {profileFacts,type ProfileFact} from "./broker-profile-facts";

// Display classification only. Never used by the strict profile approval checker.
export const FIELD_ALIASES={
  "Legal entity": [
    "Exact legal entity",
    "Australian contracting entity",
    "Australian entity disclosure",
    "SVG entity disclosure",
    "Website operator disclosure",
    "Cyprus entity disclosure",
    "New Zealand company disclosure",
    "EU legal entity disclosure",
    "Entity and disclosed licence",
    "Broker-disclosed identity",
    "Australian entity",
    "Non-Australian entity",
    "Website operator",
    "EU entity disclosure",
    "Vanuatu entity disclosure"
  ],
  "Account types": [
    "Account types"
  ],
  "Minimum deposit": [
    "Minimum deposit",
    "Starting deposit",
    "Minimum opening deposit",
    "Minimum account deposit",
    "Opening minimum",
    "Initial deposit",
    "ECN minimum deposit",
    "Minimum net deposit",
    "Published deposit requirement",
    "Published deposit requirement (scoped 2026-12-07)"
  ],
  "Spreads": [
    "Indicative starting spread",
    "Spread",
    "FX spread model",
    "EUR/USD dated spread sample",
    "Spread and commission",
    "Account name and spread model"
  ],
  "Commission": [
    "FX commission",
    "Forex commissions",
    "Commission",
    "Commission model",
    "Platform-specific FX commission",
    "Spread and commission"
  ],
  "Leverage": [
    "Maximum retail leverage",
    "Maximum advertised leverage",
    "Advertised maximum leverage",
    "Retail leverage",
    "Maximum leverage"
  ],
  "Trading platforms": [
    "Account platform availability",
    "Platform and base currency",
    "Platforms",
    "Platform",
    "Trading platforms",
    "Account platforms"
  ],
  "Instruments": [
    "Instrument categories",
    "CFD categories",
    "Published product",
    "Forex product coverage",
    "Published market menu",
    "Published instrument examples",
    "Published product categories"
  ],
  "Deposit methods": [
    "Deposit methods",
    "Funding methods",
    "Published funding methods",
    "Published funding options",
    "Funding options"
  ],
  "Withdrawal methods": [
    "Withdrawal methods"
  ],
  "Regional restrictions": [
    "Regional restrictions",
    "Regional availability",
    "Regional and client-class eligibility",
    "Regional scope",
    "Intended clients",
    "Residency scope",
    "Published residence scope",
    "Website solicitation restrictions",
    "UK website audience restriction",
    "Regional website audience",
    "International site audience",
    "Product eligibility"
  ],
  "Support": [
    "Support channels"
  ]
} as const;
export type FieldName=keyof typeof FIELD_ALIASES;
export const ACCOUNT_FIELDS:FieldName[]=["Minimum deposit","Spreads","Commission","Leverage","Trading platforms"];
export type FieldState="Verified"|"Not publicly disclosed"|"Under review"|"Not applicable";
export type FieldResult={field:FieldName|"FX pip spread";entity:string;jurisdiction:string;account:string|null;state:FieldState;reason:string;evidence:ProfileFact[]};
const invalidScope=new Set(["Not established","Multiple jurisdictions","International Markets page","International site","Malaysia-targeted international page","United Kingdom (restriction)"]);
const scoped=(f:ProfileFact)=>!!f.entity&&!f.entity.includes(" / ")&&!invalidScope.has(f.entity)&&!!f.jurisdiction&&!invalidScope.has(f.jurisdiction);
const recent=(f:ProfileFact,now:Date)=>now.getTime()-Date.parse(f.checkedOn)>=0&&now.getTime()-Date.parse(f.checkedOn)<=90*86400000;
const placeholder=/^(?:not (?:recorded|established|available|verified|publicly disclosed|applicable)|unknown|n\/?a|—|-)$/i;
/** Explicit non-disclosure and non-applicability use exact evidence markers in
 * existing unverified records. They cannot pass original full-profile approval.
 * A missing field, access error, old record or generic group disclosure never
 * establishes non-disclosure or non-applicability. */
export function explicitFieldState(f:ProfileFact,now=new Date()):FieldState|null{
 if(f.status!=="unverified"||!scoped(f)||!recent(f,now)||f.restrictions.trim().length<30)return null;
 if(f.value==="Not publicly disclosed"||f.value==="Not applicable")return f.value;
 return null;
}
export function classifyFieldEvidence(evidence:ProfileFact[],now=new Date()):{state:FieldState;reason:string}{
 if(!evidence.length)return {state:"Under review",reason:"No matching scoped evidence recorded; research incomplete."};
 if(evidence.some(f=>!scoped(f)||f.status==="conflicting"))return {state:"Under review",reason:"Entity scope or conflicting evidence requires review."};
 const current=evidence.filter(f=>recent(f,now)&&f.status!=="historical");
 if(!current.length)return {state:"Under review",reason:"Recorded evidence is historical or stale; recheck required."};
 const markers=current.map(f=>explicitFieldState(f,now));
 if(markers.every(s=>s==="Not publicly disclosed"))return {state:"Not publicly disclosed",reason:"The cited public disclosure explicitly directs the reader elsewhere for this condition."};
 if(markers.every(s=>s==="Not applicable"))return {state:"Not applicable",reason:"The cited scope or product terms establish that the field does not apply."};
 if(current.some(f=>f.status!=="source_disclosure"||placeholder.test(f.value.trim())))return {state:"Under review",reason:"Recorded values or applicability are not established."};
 // Differing current values are not silently reconciled across sources.
 if(new Set(current.map(f=>f.value.trim())).size>1)return {state:"Under review",reason:"Multiple current values require reconciliation."};
 return {state:"Verified",reason:"Current scoped broker disclosure recorded; not independent regulatory verification."};
}
export function classifyProfileFields(data:unknown,now=new Date()):FieldResult[]|null{
 const facts=profileFacts(data??[],now);if(!facts)return null;
 const groups=new Map<string,ProfileFact[]>();
 for(const f of facts){if(!scoped(f))continue;const key=JSON.stringify([f.entity,f.jurisdiction]);const list=groups.get(key)??[];list.push(f);groups.set(key,list);}
 if(!groups.size)groups.set(JSON.stringify(["Entity under review","Jurisdiction under review"]),[]);
 const out:FieldResult[]=[];
 for(const [key,fs] of groups){
  const [entity,jurisdiction]=JSON.parse(key) as [string,string];
  const add=(field:FieldName,account:string|null,evidence:ProfileFact[])=>out.push({field,entity,jurisdiction,account,evidence,...classifyFieldEvidence(evidence,now)});
  const match=(f:ProfileFact,field:FieldName)=>(FIELD_ALIASES[field] as readonly string[]).includes(f.field);
  for(const field of Object.keys(FIELD_ALIASES) as FieldName[]){if(!ACCOUNT_FIELDS.includes(field))add(field,null,fs.filter(f=>!f.account&&match(f,field)));}
  const roster=fs.filter(f=>!f.account&&f.field==="Account types"&&f.status==="source_disclosure"&&recent(f,now));
  const accounts=new Set(fs.flatMap(f=>f.account?[f.account]:[]));
  for(const f of roster)for(const a of f.value.split(";").map(s=>s.trim()).filter(Boolean))accounts.add(a);
  if(!accounts.size)for(const field of ACCOUNT_FIELDS)add(field,null,fs.filter(f=>!f.account&&match(f,field)&&explicitFieldState(f,now)!==null));
  else for(const account of accounts)for(const field of ACCOUNT_FIELDS)add(field,account,fs.filter(f=>f.account===account&&match(f,field)));
  // Extra narrowly scoped FX pip spread exceptions never satisfy the generic spread approval field.
  for(const account of accounts){const evidence=fs.filter(f=>f.account===account&&f.field==="FX pip spread");if(evidence.length)out.push({field:"FX pip spread",entity,jurisdiction,account,evidence,...classifyFieldEvidence(evidence,now)});}
 }
 return out;
}
