import type {EconomicEvent} from "./economic-events";
import {CALENDAR_CURRENCIES} from "./economic-events";
import {SMT_SOURCE_URL} from "./showmytrades-calendar";
const normalize=(name:string)=>name.normalize("NFKC").toLowerCase().replace(/[^a-z0-9]+/g," ").trim();
function record(x:unknown):Record<string,unknown>|null{return x&&typeof x==="object"&&!Array.isArray(x)?x as Record<string,unknown>:null;}
function value(x:unknown){const r=record(x);return r&&typeof r.value==="string"&&r.value.trim()&&r.value.length<=100&&r.source===SMT_SOURCE_URL?{value:r.value,source:SMT_SOURCE_URL}:undefined;}
/** Supplement only fresh, corroborated schedules. Never override official dates,
 * actuals, previous values or impact. Delayed provider figures remain labeled. */
export function mergeSecondaryCalendar(official:EconomicEvent[],snapshot:unknown,generatedAt:string,now:Date){
 const age=now.getTime()-Date.parse(generatedAt);
 if(!Number.isFinite(age)||age< -60000||age>30*60000||!Array.isArray(snapshot)||snapshot.length>3000)return {rows:official,added:0,matched:0,held:0};
 const rows=official.map(e=>({...e}));let added=0,matched=0,held=0;const seen=new Set<string>();
 for(const item of snapshot){
  const r=record(item);
  if(!r||r.provider!=="ShowMyTrades"||r.source!==SMT_SOURCE_URL||typeof r.id!=="string"||typeof r.name!=="string"||!r.name.trim()||r.name.length>240||typeof r.currency!=="string"||!(CALENDAR_CURRENCIES as readonly string[]).includes(r.currency)||typeof r.scheduledUtc!=="string"){held++;continue;}
  if(seen.has(r.id)){held++;continue;}seen.add(r.id);
  const t=Date.parse(r.scheduledUtc),past=t<=now.getTime();
  const candidate=value(r.actual),reported=candidate&&/\d/.test(candidate.value)?candidate:undefined;
  if(!Number.isFinite(t)||t<now.getTime()-6*3600000||past&&!reported||t>now.getTime()+30*86400000||r.status!=="scheduled"&&r.status!=="moved"||r.confidence!=="official"&&r.confidence!=="sources_agree"){held++;continue;}
  const impact=r.impact==="high"?"High":r.impact==="medium"?"Medium":r.impact==="low"?"Low":null;
  if(!impact){held++;continue;}
  const day=new Date(t).toISOString().slice(0,10),name=r.name,currency=r.currency;
  const exact=official.filter(e=>e.currency===currency&&normalize(e.name)===normalize(name)&&e.utc&&Date.parse(e.utc)===t);
  if(exact.length===1&&!exact[0].cancelled){const target=rows[official.indexOf(exact[0])];if(!target.forecast)target.forecast=value(r.forecast);if(past&&reported&&!target.actual){target.actual=reported;target.actualSecondary=true;}matched++;continue;}
  // Avoid adding a second listing for ambiguous same-day labels or simultaneous official releases.
  if(exact.length||rows.some(e=>e.secondary&&e.currency===currency&&normalize(e.name)===normalize(name)&&e.utc&&Date.parse(e.utc)===t)||official.some(e=>e.currency===currency&&(e.utc&&Date.parse(e.utc)===t||e.date===day&&normalize(e.name)===normalize(name)))){held++;continue;}
  rows.push({date:day,utc:new Date(t).toISOString(),currency,name,provider:"ShowMyTrades",url:SMT_SOURCE_URL,impact,forecast:value(r.forecast),previous:value(r.previous),actual:past?reported:undefined,actualSecondary:past&&!!reported,secondaryId:r.id,scheduleUnconfirmed:r.confirmedCountdown!==true,secondary:true});added++;
 }
 return {rows,added,matched,held};
}
