import {it,expect} from "vitest";
import {BOC_RATE_URL,EUROSTAT_HICP_URL,parseBocRate,parseEurostatHicp} from "../../src/lib/data/international-economic-series";
for(const [name,url,parse] of [["Bank of Canada",BOC_RATE_URL,parseBocRate],["Eurostat",EUROSTAT_HICP_URL,parseEurostatHicp]] as const){
 it.runIf(process.env.FX_LIVE_INTERNATIONAL_SERIES==="1")("validates "+name+" official data",async()=>{
  const start=Date.now(),r=await fetch(url,{headers:{Accept:"application/json"},signal:AbortSignal.timeout(20000)});
  expect(r.status).toBe(200);
  const result=parse(await r.text(),new Date());
  expect(result.rows.length).toBeGreaterThan(0);
  console.log(JSON.stringify({provider:result.provider,series:result.series,count:result.rows.length,last:result.rows.at(-1),transportMs:Date.now()-start}));
 },30000);
}
