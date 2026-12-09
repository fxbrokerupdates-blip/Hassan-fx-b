import {it,expect} from "vitest";
import {parseEmploymentRelease} from "../../src/lib/data/bls-employment-release";
const fixture=(headline:string,revision="")=>"<pre>8:30 a.m. (ET) Friday, December 4, 2026 THE EMPLOYMENT SITUATION - NOVEMBER 2026 "+headline+". "+revision+"</pre>";
it("parses signed payroll changes and prior-month revisions",()=>{
 const r=parseEmploymentRelease(fixture("Total nonfarm payroll employment was essentially unchanged in November (-6,000), and the unemployment rate changed little at 4.0 percent","The change for October was revised down by 21,000, from +165,000 to +144,000."),"2026-12-04","2026-11");
 expect(r.unemployment).toBe(4.0);expect(r.actual).toBe(-6000);expect(r.previous).toBe(165000);expect(r.revisedPrevious).toBe(144000);
});
it("handles explicit directions and missing revisions without inventing data",()=>{
 expect(parseEmploymentRelease(fixture("Total nonfarm payroll employment rose by 100,000 in November"),"2026-12-04","2026-11").actual).toBe(100000);
 const r=parseEmploymentRelease(fixture("Total nonfarm payroll employment fell by 100,000 in November"),"2026-12-04","2026-11");
 expect(r.actual).toBe(-100000);expect(r.previous).toBeNull();
});
it("rejects stale release identity and missing numeric result",()=>{
 const raw=fixture("Total nonfarm payroll employment rose by 100,000 in November");
 expect(()=>parseEmploymentRelease(raw,"2026-12-05","2026-11")).toThrow();
 expect(()=>parseEmploymentRelease(raw,"2026-12-04","2026-10")).toThrow();
 expect(()=>parseEmploymentRelease(fixture("Total nonfarm payroll employment was unchanged"),"2026-12-04","2026-11")).toThrow();
});
