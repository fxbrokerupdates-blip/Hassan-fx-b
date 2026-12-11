import type {EconomicEvent} from "./economic-events";
export const BLS_FEED="https://www.bls.gov/schedule/news_release/bls.ics";
export const BEA_FEED="https://www.bea.gov/news/schedule/ics/online-calendar-subscription.ics";
export type CalendarProvider="BLS"|"BEA";
export type CollectedEvent=EconomicEvent&{uid:string;sequence:number;cancelled:boolean;reference:string};
const months=["January","February","March","April","May","June","July","August","September","October","November","December"];
function time(raw:string,zone:string):{date:string;utc:string|null}{
 const m=/^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$/.exec(raw);
 if(!m)throw Error("Unsupported event date");
 const date=m[1]+"-"+m[2]+"-"+m[3], clock=m[4]?m[4]+":"+m[5]+":"+m[6]:null;
 const nominal=Date.parse(date+"T"+(clock??"00:00:00")+"Z");
 if(!Number.isFinite(nominal)||new Date(nominal).toISOString().slice(0,10)!==date||clock&&new Date(nominal).toISOString().slice(11,19)!==clock)throw Error("Invalid date");
 if(!clock)return {date,utc:null};
 if(m[7])return {date,utc:new Date(nominal).toISOString()};
 if(zone!=="America/New_York"&&zone!=="US/Eastern"&&zone!=="Eastern Standard Time"&&zone!=="")throw Error("Unsupported time zone");
 const matches=[4,5].map(h=>new Date(nominal+h*3600000)).filter(d=>{
  const p=new Intl.DateTimeFormat("en-CA",{timeZone:"America/New_York",year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"}).formatToParts(d);
  const get=(k:string)=>p.find(x=>x.type===k)?.value;
  return [get("year"),get("month"),get("day")].join("-")===date&&[get("hour"),get("minute"),get("second")].join(":")===clock;
 });
 if(matches.length!==1)throw Error("Ambiguous local event time");
 return {date,utc:matches[0].toISOString()};
}
function title(s:string){
 const m=/^(Consumer Price Index|Producer Price Index|Employment Situation|Real Earnings|Job Openings and Labor Turnover Survey|U\.S\. Import and Export Price Indexes)\s+(?:for\s+)?([A-Za-z]+)\s+(\d{4})$/i.exec(s);
 if(m){
  const month=months.find(x=>x.toLowerCase()===m[2].toLowerCase());if(!month)return null;
  const names:Record<string,[string,"High"|"Medium"]>={"consumer price index":["CPI","High"],"producer price index":["PPI","High"],"employment situation":["Employment situation","High"],"real earnings":["Real earnings","Medium"],"job openings and labor turnover survey":["JOLTS","High"],"u.s. import and export price indexes":["Import and export prices","Medium"]};
  const [name,impact]=names[m[1].toLowerCase()];return {name:name+" — "+month+(name==="Employment situation"?" (NFP)":""),impact,reference:m[3]+"-"+String(months.indexOf(month)+1).padStart(2,"0")};
 }
 return null;
}
function beaTitle(s:string):{name:string;impact:"High"|"Medium";reference:string}|null{
 const monthly=/^(U\.S\. International Trade in Goods and Services|Personal Income and Outlays), ([A-Za-z]+) (\d{4})$/i.exec(s);
 if(monthly){const month=months.find(x=>x.toLowerCase()===monthly[2].toLowerCase());if(!month)return null;const trade=monthly[1].startsWith("U.S.");return {name:(trade?"International trade":"Personal income and outlays")+" — "+month,impact:trade?"Medium":"High",reference:monthly[3]+"-"+String(months.indexOf(month)+1).padStart(2,"0")};}
 const q=/\b([1-4])(?:st|nd|rd|th) Quarter(?: and Year)? (\d{4})\b/i.exec(s);
 if(!q)return null;
 const reference=q[2]+"-Q"+q[1];
 if(/^U\.S\. International Transactions and Investment Position,/i.test(s))return {name:"International transactions and investment position — Q"+q[1],impact:"Medium",reference};
 if(!/^(GDP \(|Gross Domestic Product,)/i.test(s))return null;
 const estimate=/\((Advance|Second|Third) Estimate\)/i.exec(s);
 if(!estimate)return null;
 return {name:"GDP — Q"+q[1]+" "+estimate[1].toLowerCase()+" estimate",impact:"High",reference};
}
function parseOfficialCalendar(raw:string,provider:CalendarProvider):CollectedEvent[]{
 if(raw.length>2_000_000||!/^BEGIN:VCALENDAR\s/im.test(raw)||!/^END:VCALENDAR\s*$/im.test(raw))throw Error("Invalid calendar envelope");
 const lines=raw.replace(/\r?\n[ \t]/g,"").split(/\r?\n/),out:CollectedEvent[]=[],seen=new Set<string>(),keys=new Set<string>();
 let block:Map<string,{params:string;value:string}>|null=null;
 for(const line of lines){
  if(line==="BEGIN:VEVENT"){if(block)throw Error("Nested event");block=new Map();continue;}
  if(line==="END:VEVENT"){
   if(!block)throw Error("Invalid event");
   const summary=block.get("SUMMARY")?.value.replace(/\\([,;\\])/g,"$1").trim()??"",info=provider==="BLS"?title(summary):beaTitle(summary);
   if(info){
    const uid=block.get("UID")?.value,dt=block.get("DTSTART"),seq=block.get("SEQUENCE")?.value??"0",status=block.get("STATUS")?.value??"CONFIRMED";
    if(!uid||uid.length>300||!dt||! /^\d{1,9}$/.test(seq)||!["CONFIRMED","TENTATIVE","CANCELLED"].includes(status)||block.has("RRULE")||block.has("RECURRENCE-ID"))throw Error("Unsupported event identity");
    if(provider==="BEA"&&!dt.value.endsWith("Z"))throw Error("BEA release time must be explicit UTC");
    const when=time(dt.value,/\bTZID=([^;]+)/.exec(dt.params)?.[1]??"");
    const key=info.name+"|"+info.reference;
    if(seen.has(uid)||keys.has(key))throw Error("Duplicate calendar identity");
    seen.add(uid);keys.add(key);out.push({...info,...when,utc:status==="TENTATIVE"?null:when.utc,uid:provider==="BEA"?"bea:"+uid:uid,sequence:Number(seq),cancelled:status==="CANCELLED",currency:"USD",provider,url:provider==="BEA"?BEA_FEED:BLS_FEED});
   }
   block=null;continue;
  }
  if(block){const m=/^([A-Z-]+)((?:;[^:]*)?):(.*)$/i.exec(line);if(m){const k=m[1].toUpperCase();if(["SUMMARY","UID","DTSTART","SEQUENCE","STATUS","RRULE","RECURRENCE-ID"].includes(k)){if(block.has(k))throw Error("Duplicate event property");block.set(k,{params:m[2],value:m[3]});}}}
 }
 if(block||!out.length||out.length>500)throw Error("No supported official events");
 return out;
}
export function parseBlsCalendar(raw:string){return parseOfficialCalendar(raw,"BLS");}
export function parseBeaCalendar(raw:string){return parseOfficialCalendar(raw,"BEA");}
export function mergeCollectedEvents(curated:EconomicEvent[],collected:CollectedEvent[]):EconomicEvent[]{
 const remaining=curated.filter(e=>!collected.some(c=>e.provider===c.provider&&e.name===c.name&&Math.abs(Date.parse(e.date)-Date.parse(c.date))<100*86400000));
 // Preserve evidence only when the collected schedule matches the exact release.
 const enriched=collected.map(c=>{
  const matches=curated.filter(e=>e.provider===c.provider&&e.currency===c.currency&&e.name===c.name&&e.date===c.date&&e.utc&&c.utc&&Date.parse(e.utc)===Date.parse(c.utc));
  if(matches.length!==1||c.cancelled||!c.utc)return c;
  const e=matches[0];
  return {...c,actual:e.actual,previous:e.previous,revisedPrevious:e.revisedPrevious,forecast:e.forecast};
 });
 return [...remaining,...enriched];
}

/** Dynamic reminders use only fresh, confirmed collected records. Known moved,
 * cancelled, tentative or stale records suppress matching static fallback. */
export function officialReminderBatches(curated:EconomicEvent[],curatedChecked:string,collected:(CollectedEvent&{checkedAt:string})[],health:{source:string;lastSuccess:string|null;status:string|null}[],now:Date){
 const age=(stamp:string|null)=>now.getTime()-Date.parse(stamp??"");
 const fresh=(stamp:string|null)=>Number.isFinite(age(stamp))&&age(stamp)>=0&&age(stamp)<=24*3600000;
 const known=(e:EconomicEvent)=>collected.some(c=>c.provider===e.provider&&c.name===e.name&&Math.abs(Date.parse(c.date)-Date.parse(e.date))<100*86400000);
 const fallback=curated.filter(e=>!known(e)&&!e.secondary&&!e.scheduleUnconfirmed);
 const batches=[{checked:curatedChecked,rows:fallback}];
 for(const c of collected){
  const h=health.find(x=>x.source===c.provider);
  if(!h||h.status!=="success"||!fresh(h.lastSuccess)||!fresh(c.checkedAt)||c.cancelled||!c.utc||c.scheduleUnconfirmed)continue;
  if(!Number.isFinite(Date.parse(c.utc))||Date.parse(c.utc)<=now.getTime()||Date.parse(c.utc)>now.getTime()+60*60000)continue;
  const checked=c.checkedAt.slice(0,10);let batch=batches.find(x=>x.checked===checked);
  if(!batch){batch={checked,rows:[]};batches.push(batch);}
  batch.rows.push(c);
 }
 return batches;
}
