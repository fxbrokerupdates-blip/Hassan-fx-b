import {describe,it,expect} from "vitest";
import {profileFacts,evidenceLabel,profileGaps} from "@/lib/data/broker-profile-facts";
const now=new Date("2026-12-04T12:00:00Z");
const fact={category:"account",field:"Minimum deposit",value:"Not recorded",entity:"Fixture Entity Ltd",jurisdiction:"Cyprus",account:"Standard",source:"https://www.icmarkets.eu/en/trading-accounts/overview",checkedOn:"2026-12-04",status:"source_disclosure",restrictions:"Confirm entity and eligibility"};
describe("broker source facts",()=>{
 it("accepts scoped facts but rejects cross-entity ambiguity, unsafe links, duplicate entries and impossible dates",()=>{
  expect(profileFacts([fact],now)).toHaveLength(1);
  for(const bad of [{...fact,entity:"Not established"},{...fact,source:"https://user:password@example.com"},{...fact,checkedOn:"2026-02-30"},{...fact,checkedOn:"2026-12-05"},{...fact,private_note:"not public"}])expect(profileFacts([bad],now)).toBeNull();
  expect(profileFacts([fact,fact],now)).toBeNull();
 });
 it("distinguishes stale and conflicting evidence from recent broker disclosures",()=>{
  const f=profileFacts([{...fact,checkedOn:"2026-01-01"}],now)![0];expect(evidenceLabel(f,now)).toContain("Historical");
  expect(evidenceLabel({...f,status:"conflicting"},now)).toContain("Conflicting");
  expect(profileGaps({profile_facts:[]},now).missing).toContain("Current scoped account evidence");
 });
});
