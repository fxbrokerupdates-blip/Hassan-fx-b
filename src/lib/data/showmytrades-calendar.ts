// Candidate secondary provider: public calendar terms permit website display,
// but prohibit publishing a standalone public API. Not a primary real-time feed.
// https://showmytrades.com/docs/api/economic-calendar
import {CALENDAR_CURRENCIES} from "./economic-events";
export const SMT_CALENDAR_URL="https://showmytrades.com/api/public/calendar/v1?days=30&impact=all";
export const SMT_SOURCE_URL="https://showmytrades.com/tools/economic-calendar";
export const SMT_MIN_REFRESH_MS=15*60*1000;
const impactLevels=["high","medium","low","holiday"] as const;
const statuses=["scheduled","moved","tentative"] as const;
const confidences=["official","sources_agree","single_source","sources_disagree"] as const;
function object(value:unknown):Record<string,unknown>{
 if(!value||typeof value!=="object"||Array.isArray(value))throw Error("Invalid calendar object");
 return value as Record<string,unknown>;
}
function str(value:unknown,max:number,empty=false):string{
 if(typeof value!=="string"||value.length>max||(!empty&&!value.trim())||Array.from(value).some(c=>c.charCodeAt(0)<32||c.charCodeAt(0)===127))throw Error("Invalid calendar text");
 return value.trim();
}
function choice<T extends string>(value:unknown,allowed:readonly T[]):T{
 if(typeof value!=="string"||!allowed.includes(value as T))throw Error("Unsupported calendar field");
 return value as T;
}
function utc(value:unknown):string{
 const raw=str(value,40);
 if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(raw))throw Error("Invalid UTC timestamp");
 const ms=Date.parse(raw);
 if(!Number.isFinite(ms)||new Date(ms).toISOString().slice(0,19)!==raw.slice(0,19))throw Error("Invalid UTC date");
 return new Date(ms).toISOString();
}
function numberTime(value:unknown):number{
 if(typeof value!=="number"||!Number.isSafeInteger(value)||value<0||value>253402300799)throw Error("Invalid Unix time");
 return value;
}
function sourceValue(value:unknown){const v=str(value,100,true);return v?{value:v,source:SMT_SOURCE_URL}:undefined;}
export function parseShowMyTradesCalendar(raw:string,receivedAt:Date){
 if(raw.length>2_000_000)throw Error("Calendar response too large");
 const body=object(JSON.parse(raw)),server=numberTime(body.server_time),generated=utc(body.generated_at);
 if(Date.parse(utc(body.server_time_iso))!==server*1000)throw Error("Calendar clock mismatch");
 const age=receivedAt.getTime()-Date.parse(generated);
 if(!Number.isFinite(age)||age>30*60*1000||age< -60_000)throw Error("Stale or future calendar snapshot");
 if(!Array.isArray(body.events)||body.events.length>3000||body.count!==body.events.length)throw Error("Invalid calendar count");
 const seen=new Set<string>();
 const rows=body.events.map(item=>{
  const e=object(item),id=str(e.id,300),time=utc(e.time),ts=numberTime(e.ts);
  if(seen.has(id)||Date.parse(time)!==ts*1000)throw Error("Duplicate or inconsistent event identity");
  seen.add(id);
  const status=choice(e.status,statuses),confidence=choice(e.confidence,confidences);
  const impact=choice(e.impact,impactLevels),currency=choice(e.currency,CALENDAR_CURRENCIES);
  const forecast=sourceValue(e.forecast),previous=sourceValue(e.previous),actual=sourceValue(e.actual);
  if(actual&&ts*1000>receivedAt.getTime())throw Error("Actual value before scheduled release");
  const period=str(e.period,40,true),movedFrom=str(e.moved_from,40,true);
  if(movedFrom)utc(movedFrom);
  return {id,currency,name:str(e.title,240),scheduledUtc:time,
   confirmedCountdown:status!=="tentative"&&confidence==="official"&&impact!=="holiday",
   impact,status,confidence,period,movedFrom,forecast,previous,actual,
   provider:"ShowMyTrades" as const,source:SMT_SOURCE_URL};
 });
 return {generatedAt:generated,receivedAt:receivedAt.toISOString(),rows};
}
