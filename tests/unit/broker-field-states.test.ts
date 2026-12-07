import {describe,it,expect} from "vitest";
import fs from "node:fs";
import {classifyProfileFields,classifyFieldEvidence,explicitFieldState,FIELD_ALIASES} from "@/lib/data/broker-field-states";
import {profileFacts} from "@/lib/data/broker-profile-facts";
const now=new Date("2026-12-05T12:00:00Z");
const base={category:"account",field:"Minimum deposit",value:"USD 100",entity:"Fixture Ltd",jurisdiction:"Cyprus",account:"Standard",source:"https://www.icmarkets.eu/en/trading-accounts/overview",checkedOn:"2026-12-05",status:"source_disclosure",restrictions:"Exact public account opening disclosure for the named entity and account."};
const fact=(patch:Record<string,unknown>={})=>profileFacts([{...base,...patch}],now)![0];
describe("public broker field classifications (not approval)",()=>{
 it("distinguishes all four states with explicit evidence; absent research never means non-disclosure",()=>{
  expect(classifyFieldEvidence([],now).state).toBe("Under review");
  expect(classifyFieldEvidence([fact()],now).state).toBe("Verified");
  for(const value of ["Not publicly disclosed","Not applicable"] as const){
   const f=fact({status:"unverified",value});
   expect(explicitFieldState(f,now)).toBe(value);
   expect(classifyFieldEvidence([f],now).state).toBe(value);
   expect(classifyFieldEvidence([f,fact()],now).state).toBe("Under review");
   expect(explicitFieldState({...f,checkedOn:"2026-01-01"},now)).toBeNull();
  }
  for(const patch of [{status:"conflicting"},{status:"historical"},{status:"unverified"},{value:"Not recorded"},{value:"Not publicly disclosed"},{checkedOn:"2026-01-01"}])expect(classifyFieldEvidence([fact(patch)],now).state).toBe("Under review");
  expect(classifyFieldEvidence([fact(),fact({value:"USD 200",source:"https://www.icmarkets.eu/en/other"})],now).state).toBe("Under review");
 });
 it("recognizes the scoped deposit evidence import without dropping conflicts",()=>{
  const evidence=[fact({field:"Published deposit requirement (scoped 2026-12-07)"})];
  expect(classifyProfileFields(evidence,now)!.find(x=>x.field==="Minimum deposit"&&x.account==="Standard")?.state).toBe("Verified");
  expect(classifyProfileFields([...evidence,fact({status:"conflicting"})],now)!.find(x=>x.field==="Minimum deposit"&&x.account==="Standard")?.state).toBe("Under review");
 });
 it("does not transfer between entities or accounts",()=>{
  const fields=classifyProfileFields([fact(),fact({entity:"Another Ltd",account:"Pro",value:"USD 500"})],now)!;
  expect(fields.filter(x=>x.state==="Verified").map(x=>[x.entity,x.account])).toEqual([["Fixture Ltd","Standard"],["Another Ltd","Pro"]]);
  expect(fields.filter(x=>x.field==="Spreads").every(x=>x.state==="Under review")).toBe(true);
 });
 it("classifies the complete 100-profile inventory in ten independent batches",()=>{
  const rows=JSON.parse(fs.readFileSync("research/broker-profile-inventory-2026-12-04.json","utf8")) as {slug:string;research:{facts:unknown}}[];
  expect(rows).toHaveLength(100);expect(new Set(rows.map(x=>x.slug)).size).toBe(100);
  const totals:Record<string,number>={"Verified":0,"Under review":0,"Not publicly disclosed":0,"Not applicable":0};
  for(let n=0;n<10;n++){
   const counts={...totals};for(const k of Object.keys(counts))counts[k]=0;
   for(const row of rows.slice(n*10,n*10+10)){
    const matrix=classifyProfileFields(row.research.facts,now);expect(matrix,row.slug).not.toBeNull();
    expect(Object.keys(FIELD_ALIASES).every(field=>matrix!.some(f=>f.field===field)),row.slug).toBe(true);
    for(const f of matrix!){counts[f.state]++;totals[f.state]++;if(f.state!=="Under review")expect(f.evidence.length).toBeGreaterThan(0);}
   }
   console.log("FIELD_BATCH",JSON.stringify({batch:n+1,profiles:10,counts}));
  }
  expect(totals["Not publicly disclosed"]).toBeGreaterThan(0);
  expect(totals["Not applicable"]).toBeGreaterThan(0);
  console.log("FIELD_TOTAL",JSON.stringify(totals));
 });
});
