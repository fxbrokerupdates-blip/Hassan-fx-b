import {describe,it,expect} from "vitest";
import {ENTITY_EVIDENCE,entityEvidenceFor,searchEntityEvidence,entityDisclosureLabel} from "../../src/lib/data/broker-entity-evidence";
describe("entity-specific public register evidence",()=>{
 it("keeps fourteen different exact legal entities and licence references",()=>{
  expect(ENTITY_EVIDENCE).toHaveLength(14);
  expect(new Set(ENTITY_EVIDENCE.map(e=>e.licence)).size).toBe(14);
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

describe("regulator research search",()=>{
 const brokers=ENTITY_EVIDENCE.map(e=>({slug:e.slug,name:e.brand,is_sample:false}));
 it("searches by legal entity, licence, domain and jurisdiction",()=>{
  expect(searchEntityEvidence(brokers,"078/07").map(e=>e.slug)).toEqual(["fxpro"]);
  expect(searchEntityEvidence(brokers,"First Prudential").map(e=>e.slug)).toEqual(["fp-markets"]);
  expect(searchEntityEvidence(brokers,"278/15").map(e=>e.slug)).toEqual(["tickmill"]);
  expect(searchEntityEvidence(brokers,"422/22").map(e=>e.slug)).toEqual(["swissquote"]);
  expect(searchEntityEvidence(brokers,"250/14").map(e=>e.slug)).toEqual(["plus500"]);
  expect(searchEntityEvidence(brokers,"319/17").map(e=>e.slug)).toEqual(["capital-com"]);
  expect(searchEntityEvidence(brokers,"201/13").map(e=>e.slug)).toEqual(["admirals"]);
  expect(searchEntityEvidence(brokers,"183/12").map(e=>e.slug)).toEqual(["hfm"]);
  expect(searchEntityEvidence(brokers,"194/13").map(e=>e.slug)).toEqual(["fxopen"]);
  expect(searchEntityEvidence(brokers,"www.exness.eu").map(e=>e.slug)).toEqual(["exness"]);
  expect(searchEntityEvidence(brokers,"cysec","Cyprus")).toHaveLength(14);
  expect(searchEntityEvidence(brokers,"","Australia")).toEqual([]);
 });
 it("excludes sample, mismatched and absent profiles; differentiates source links",()=>{
  expect(searchEntityEvidence([{slug:"etoro",name:"eToro",is_sample:true}],"109/10")).toEqual([]);
  expect(searchEntityEvidence([{slug:"etoro",name:"Unrelated",is_sample:false}],"")).toEqual([]);
  expect(searchEntityEvidence([],"")).toEqual([]);
  expect(entityDisclosureLabel(ENTITY_EVIDENCE.find(e=>e.slug==="fxpro")!)).toBe("Official regulator reference");
  expect(entityDisclosureLabel(ENTITY_EVIDENCE.find(e=>e.slug==="exness")!)).toBe("Official broker disclosure");
 });
});
