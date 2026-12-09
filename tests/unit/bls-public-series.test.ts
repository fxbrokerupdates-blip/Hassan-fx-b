import {it,expect} from "vitest";
import {BLS_SERIES,parseBlsSeries,deriveBlsLatest} from "../../src/lib/data/bls-public-series";
const now=new Date("2026-12-09T12:00:00Z");
const data=(year:string,period:string,value:string)=>({year,period,value,footnotes:[]});
const body=(key:keyof typeof BLS_SERIES,rows:unknown[])=>JSON.stringify({status:"REQUEST_SUCCEEDED",Results:{series:[{seriesID:BLS_SERIES[key],data:rows}]}});
it("derives only latest-revisable year-on-year CPI and exact-month payroll change",()=>{
 const cpi=parseBlsSeries(body("CPI",[data("2026","M10","306"),data("2025","M10","300")]),"CPI",now);
 expect(deriveBlsLatest(cpi,"2026-10")).toEqual({period:"2026-10",value:2,unit:"percent-yoy",vintage:"latest-revisable"});
 const payroll=parseBlsSeries(body("PAYROLLS",[data("2026","M11","160000"),data("2026","M10","160006")]),"PAYROLLS",now);
 expect(deriveBlsLatest(payroll,"2026-11")?.value).toBe(-6000);
 expect(deriveBlsLatest(payroll,"2026-10")).toBeNull();
});
it("never substitutes missing periods or annual averages",()=>{
 const cpi=parseBlsSeries(body("CPI",[data("2026","M10","306"),data("2025","M09","300"),data("2025","M13","301")]),"CPI",now);
 expect(deriveBlsLatest(cpi,"2026-10")).toBeNull();
 expect(deriveBlsLatest(cpi,"2026-11")).toBeNull();
});
it("rejects mismatched series, duplicate observations and invalid values",()=>{
 const row=data("2026","M11","4.0");
 expect(()=>parseBlsSeries(body("CPI",[row]),"UNEMPLOYMENT",now)).toThrow();
 expect(()=>parseBlsSeries(body("UNEMPLOYMENT",[row,row]),"UNEMPLOYMENT",now)).toThrow();
 expect(()=>parseBlsSeries(body("UNEMPLOYMENT",[data("2026","M11","101")]),"UNEMPLOYMENT",now)).toThrow();
 expect(()=>parseBlsSeries(body("UNEMPLOYMENT",[data("2027","M01","4")]),"UNEMPLOYMENT",now)).toThrow();
});
