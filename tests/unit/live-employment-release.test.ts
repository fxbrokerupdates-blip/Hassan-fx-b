import {it,expect} from "vitest";
import {parseEmploymentRelease} from "../../src/lib/data/bls-employment-release";
it.runIf(process.env.FX_LIVE_EMPLOYMENT_RELEASE==="1")("validates official archived November payroll release",async()=>{
 const start=Date.now();
 const response=await fetch("https://www.bls.gov/news.release/archives/empsit_12042026.htm",{signal:AbortSignal.timeout(15000),redirect:"error",headers:{Accept:"text/html"}});
 expect(response.status).toBe(200);
 const result=parseEmploymentRelease(await response.text(),"2026-12-04","2026-11");
 expect(result.actual).toBe(-6000);
 expect(result.previous).toBe(165000);
 expect(result.revisedPrevious).toBe(144000);
 console.log(JSON.stringify({...result,transportMs:Date.now()-start}));
},20000);
