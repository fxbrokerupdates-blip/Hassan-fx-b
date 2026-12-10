import {it,expect} from "vitest";
import {BLS_SERIES,seriesUrl,parseBlsSeries,deriveBlsLatest,type BlsSeries} from "../../src/lib/data/bls-public-series";
it.runIf(process.env.FX_LIVE_BLS_SERIES==="1")("validates five real public series within free query budget",async()=>{
 const results=[];
 for(const key of Object.keys(BLS_SERIES) as BlsSeries[]){
  const start=Date.now(),r=await fetch(seriesUrl(key),{headers:{Accept:"application/json"},redirect:"error",signal:AbortSignal.timeout(15000)});
  expect(r.status,key).toBe(200);
  const s=parseBlsSeries(await r.text(),key,new Date()),last=s.rows.at(-1)!;
  results.push({series:key,count:s.rows.length,lastPeriod:last.period,latestDerived:deriveBlsLatest(s,last.period),transportMs:Date.now()-start});
 }
 console.log(JSON.stringify({requests:5,results}));
},90000);
