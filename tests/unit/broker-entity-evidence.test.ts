import {describe,it,expect} from "vitest";
import {ENTITY_EVIDENCE,entityEvidenceFor} from "../../src/lib/data/broker-entity-evidence";
describe("entity-specific public register evidence",()=>{
 it("keeps seven different exact legal entities and licence references",()=>{
  expect(ENTITY_EVIDENCE).toHaveLength(7);
  expect(new Set(ENTITY_EVIDENCE.map(e=>e.licence)).size).toBe(7);
  for(const row of ENTITY_EVIDENCE){
   expect(new URL(row.register).hostname).toBe("www.cysec.gov.cy");
   expect(new URL(row.disclosureUrl).protocol).toBe("https:");
   expect(row.domains.length).toBeGreaterThan(0);
   expect(entityEvidenceFor({slug:row.slug,name:row.brand,is_sample:false})).toEqual([row]);
  }
 });
 it("does not attribute a licence to sample, mismatched or arbitrary brand",()=>{
  expect(entityEvidenceFor({slug:"ic-markets",name:"IC Markets clone",is_sample:false})).toEqual([]);
  expect(entityEvidenceFor({slug:"ic-markets",name:"IC Markets",is_sample:true})).toEqual([]);
  expect(entityEvidenceFor({slug:"unknown",name:"IC Markets",is_sample:false})).toEqual([]);
 });
 it("retains the Exness retail restriction and different approved domains",()=>{
  const exness=entityEvidenceFor({slug:"exness",name:"Exness",is_sample:false})[0];
  expect(exness.disclosure).toContain("do not provide trading services to retail clients");
  expect(exness.domains).toEqual(["www.exness.eu"]);
 });
});
