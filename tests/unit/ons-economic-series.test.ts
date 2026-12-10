import {it,expect} from "vitest";
import {parseOnsCpi,ONS_CPI_URL} from "../../src/lib/data/ons-economic-series";
const now=new Date("2026-12-09T13:00:00Z");
const fixture=(months:unknown[])=>JSON.stringify({description:{cdid:"D7G7",datasetId:"MM23",title:"CPI ANNUAL RATE 00: ALL ITEMS 2015=100"},months});
it("accepts exact UK CPI identity and preserves missing months",()=>{
 expect(parseOnsCpi(fixture([{year:"2026",month:"OCT",date:"2026 OCT",value:"3.1"},{year:"2026",month:"NOV",date:"2026 NOV",value:""}]),now).rows).toEqual([{period:"2026-10",value:3.1,status:null}]);
});
it("rejects duplicate periods and a wrong series",()=>{
 const row={year:"2026",month:"10",value:"3.1"};
 expect(()=>parseOnsCpi(fixture([row,row]),now)).toThrow();
 expect(()=>parseOnsCpi(fixture([row]).replace("D7G7","OTHER"),now)).toThrow();
});
it.runIf(process.env.FX_LIVE_ONS_SERIES==="1")("validates real ONS UK CPI response",async()=>{
 const start=Date.now();
 const r=await fetch(ONS_CPI_URL,{headers:{Accept:"application/json"},signal:AbortSignal.timeout(20000),redirect:"error"});
 expect(r.status).toBe(200);
 const raw=await r.text();
 const body=JSON.parse(raw);console.log(JSON.stringify({first:body.months?.[0],last:body.months?.at(-1)}));
 const parsed=parseOnsCpi(raw,new Date());
 expect(parsed.rows.length).toBeGreaterThan(0);
 console.log(JSON.stringify({provider:parsed.provider,series:parsed.series,count:parsed.rows.length,latest:parsed.rows.at(-1),transportMs:Date.now()-start}));
},30000);
