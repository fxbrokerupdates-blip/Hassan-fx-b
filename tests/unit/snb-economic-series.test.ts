import {it,expect} from "vitest";
import {parseSnbRate,SNB_RATE_URL} from "../../src/lib/data/snb-economic-series";
const now=new Date("2026-12-09T14:00:00Z");
const raw='"CubeId";"snbgwdzid"\n"PublishingDate";"2026-12-07 10:00"\n\n"Date";"D0";"Value"\n"2026-12-07";"LZ";"0.5"\n"2026-12-07";"SARON";"0.45"\n"2026-12-08";"LZ";';
it("selects only SNB policy rate LZ and preserves missing observations",()=>{
 expect(parseSnbRate(raw,now).rows).toEqual([{period:"2026-12-07",value:0.5,status:null}]);
 expect(()=>parseSnbRate(raw.replace("snbgwdzid","other"),now)).toThrow();
 expect(()=>parseSnbRate(raw+'\n"2026-12-07";"LZ";"1.0"',now)).toThrow();
});
it.runIf(process.env.FX_LIVE_SNB==="1")("retrieves actual official SNB policy rates",async()=>{
 const start=Date.now(),r=await fetch(SNB_RATE_URL,{headers:{Accept:"text/csv"},signal:AbortSignal.timeout(20000),redirect:"error"});
 expect(r.status).toBe(200);
 const parsed=parseSnbRate(await r.text(),new Date());
 expect(parsed.rows.length).toBeGreaterThan(0);
 console.log(JSON.stringify({provider:parsed.provider,count:parsed.rows.length,latest:parsed.rows.at(-1),transportMs:Date.now()-start}));
},30000);
