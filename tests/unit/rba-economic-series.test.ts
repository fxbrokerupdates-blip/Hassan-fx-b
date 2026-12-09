import {it,expect} from "vitest";
import {parseRbaTarget,RBA_TARGET_URL} from "../../src/lib/data/rba-economic-series";
const now=new Date("2026-12-09T14:00:00Z");
it("selects target by official series ID, not other rate columns",()=>{
 const raw="Title,Cash Rate,Cash Rate Target\nSeries ID,FIRMMCR,FIRMMCRTD\n07/12/2026,4.59,4.60\n08-Dec-2026,4.59,4.60";
 expect(parseRbaTarget(raw,now).rows.map(r=>r.value)).toEqual([4.6,4.6]);
 expect(parseRbaTarget(raw.replace("08-Dec-2026","08 Dec 2026"),now).rows.map(r=>r.value)).toEqual([4.6,4.6]);
 expect(()=>parseRbaTarget(raw.replace("FIRMMCRTD","OTHER"),now)).toThrow();
});
it.runIf(process.env.FX_LIVE_RBA==="1")("retrieves genuine RBA daily target CSV",async()=>{
 const start=Date.now(),r=await fetch(RBA_TARGET_URL,{signal:AbortSignal.timeout(20000),headers:{Accept:"text/csv"}});
 expect(r.status).toBe(200);
 const text=await r.text();
 console.log("RBA metadata",text.split(/\r?\n/).slice(0,12).map(x=>x.slice(0,250)));
 const parsed=parseRbaTarget(text,new Date());expect(parsed.rows.length).toBeGreaterThan(0);
 console.log(JSON.stringify({provider:parsed.provider,count:parsed.rows.length,latest:parsed.rows.at(-1),transportMs:Date.now()-start}));
},30000);
