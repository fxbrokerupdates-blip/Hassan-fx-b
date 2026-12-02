import {describe,it,expect} from "vitest";
import {SEC_BROKER,isSecBrokerFeed,secBrokerMapping,secContactUserAgent,parseSecBrokerFilings} from "../../src/lib/news/sec-filings";
const now=new Date("2026-12-02T12:00:00Z");
const recent={accessionNumber:["0001381197-26-000163"],form:["10-Q"],acceptanceDateTime:["2026-11-05T21:01:47Z"],filingDate:["2026-11-05"]};
const fixture={cik:1381197,name:"Interactive Brokers Group, Inc.",filings:{recent}};
describe("SEC broker parent filings",()=>{
 it("uses an exact SEC URL and broker mapping",()=>{
  expect(isSecBrokerFeed(SEC_BROKER.feed)).toBe(true);
  for(const u of [SEC_BROKER.feed+"?x=1",SEC_BROKER.feed.replace("https:","http:"),"https://other.invalid/submissions/CIK0001381197.json"])expect(isSecBrokerFeed(u)).toBe(false);
  const b={slug:"interactive-brokers",name:"Interactive Brokers",status:"active",is_sample:false};
  expect(secBrokerMapping(b)).toBe(true);
  expect(secBrokerMapping({...b,is_sample:true})).toBe(false);
  expect(secBrokerMapping({...b,status:"archived"})).toBe(false);
  expect(secBrokerMapping({...b,name:"Unrelated broker"})).toBe(false);
 });
 it("requires an explicit operator contact with no newline injection",()=>{
  expect(secContactUserAgent(undefined)).toBeNull();
  expect(secContactUserAgent("bad\nHeader: x")).toBeNull();
  expect(secContactUserAgent("operator@example.invalid")).toBe("FX Broker Updates operator@example.invalid");
 });
 it("constructs exact filing references and preserves acceptance timestamps",()=>{
  const rows=parseSecBrokerFilings(JSON.stringify(fixture),now);
  expect(rows).toHaveLength(1);
  expect(rows[0]).toMatchObject({link:"https://www.sec.gov/Archives/edgar/data/1381197/000138119726000163/0001381197-26-000163-index.htm",publishedAt:"2026-11-05T21:01:47.000Z"});
  expect(rows[0].summary).toContain("listed parent company");
 });
 it("rejects wrong issuers and broken array shapes",()=>{
  for(const patch of [{cik:1},{name:"Different issuer"},{filings:{recent:{...recent,form:[]}}}])expect(()=>parseSecBrokerFilings(JSON.stringify({...fixture,...patch}),now)).toThrow();
 });
 it("ignores ownership filings, stale/future timestamps and malformed accession identifiers",()=>{
  for(const patch of [{form:["4"]},{acceptanceDateTime:["2026-12-03T00:00:00Z"]},{acceptanceDateTime:["2026-10-01T00:00:00Z"]},{acceptanceDateTime:["2026-11-05"]},{accessionNumber:["../../bad"]},{filingDate:["2026-11-31"]}]){
   expect(parseSecBrokerFilings(JSON.stringify({...fixture,filings:{recent:{...recent,...patch}}}),now)).toEqual([]);
  }
 });
});
