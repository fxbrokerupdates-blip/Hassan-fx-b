// Analyze manually or permissibly collected comparable release observations.
// No external scraping, generated timestamps or fabricated benchmark entries.
import {readFileSync} from "node:fs";
const timestamp=v=>{if(typeof v!=="string"||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(v)||!Number.isFinite(Date.parse(v)))throw Error("Invalid UTC timestamp");return Date.parse(v);};
function analyze(rows){
 if(!Array.isArray(rows))throw Error("Expected observation array");
 const ids=new Set(),valid=[],excluded=[];
 for(const row of rows){
  if(!row||typeof row.eventId!=="string"||!row.eventId.trim()||ids.has(row.eventId))throw Error("Missing or duplicate event identity");
  ids.add(row.eventId);
  try{
   if(typeof row.evidence!=="string"||!row.evidence.trim()||row.comparable!==true||row.clockVerified!==true||row.sameReleaseValue!==true)throw Error("Unverified comparable evidence");
   const scheduled=timestamp(row.scheduledUtc),official=timestamp(row.officialObservedUtc),ours=timestamp(row.oursObservedUtc),ff=timestamp(row.forexFactoryObservedUtc),inv=timestamp(row.investingObservedUtc);
   if(Math.min(official,ours,ff,inv)<scheduled)throw Error("Pre-release observation");
   valid.push({eventId:row.eventId,oursMs:ours-official,ffMs:ours-ff,investingMs:ours-inv});
  }catch(e){excluded.push({eventId:row.eventId,reason:e.message});}
 }
 const stats=values=>{if(!values.length)return null;const v=[...values].sort((a,b)=>a-b);return {min:v[0],median:v.length%2?v[(v.length-1)/2]:(v[v.length/2-1]+v[v.length/2])/2,p95:v[Math.ceil(v.length*.95)-1],max:v.at(-1)};};
 return {observed:rows.length,comparable:valid.length,excluded,required:50,minimumSampleMet:valid.length>=50,relativeToOfficialMs:stats(valid.map(x=>x.oursMs)),relativeToForexFactoryMs:stats(valid.map(x=>x.ffMs)),relativeToInvestingMs:stats(valid.map(x=>x.investingMs)),fasterThanForexFactory:valid.filter(x=>x.ffMs<0).length,fasterThanInvesting:valid.filter(x=>x.investingMs<0).length,interpretation:"Negative comparison means earlier observation on our website, not guaranteed publication speed. Observation times include measurement latency."};
}
if(process.argv[2]==="--self-test"){
 const row={eventId:"synthetic-unit-fixture",scheduledUtc:"2026-12-01T12:00:00Z",officialObservedUtc:"2026-12-01T12:00:01Z",oursObservedUtc:"2026-12-01T12:00:02Z",forexFactoryObservedUtc:"2026-12-01T12:00:03Z",investingObservedUtc:"2026-12-01T12:00:04Z",evidence:"test fixture only",comparable:true,clockVerified:true,sameReleaseValue:true};
 const r=analyze([row]);if(r.minimumSampleMet||r.fasterThanForexFactory!==1||r.relativeToOfficialMs.median!==1000||analyze([{...row,clockVerified:false}]).comparable!==0||analyze([]).minimumSampleMet)throw Error("Benchmark regression");
 console.log("PASS synthetic calculation self-test; no genuine release benchmark claimed");
}else{
 if(!process.argv[2])throw Error("Usage: node scripts/calendar-release-benchmark.mjs <observations.json>");
 const r=analyze(JSON.parse(readFileSync(process.argv[2],"utf8")));console.log(JSON.stringify(r,null,2));if(!r.minimumSampleMet)process.exitCode=2;
}
