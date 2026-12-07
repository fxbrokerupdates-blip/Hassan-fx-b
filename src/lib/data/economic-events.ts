export type EconomicEvent={date:string;utc:string|null;currency:string;name:string;provider:string;url:string;impact:"High"|"Medium"};
export const bls="https://www.bls.gov/schedule/2026/12_sched_list.htm",bea="https://www.bea.gov/news/schedule",fed="https://www.federalreserve.gov/monetarypolicy/fomccalendars.htm",ecb="https://www.ecb.europa.eu/press/calendars/mgcgc/html/index.en.html";
export const ECONOMIC_SCHEDULE_CHECKED="2026-12-02";
// Published schedule references reviewed on 2026-12-07; cached source versions may lag.
// Do not advance the reminder freshness date without a confirmed current source.
export const SCHEDULE_REFERENCE_REVIEWED="2026-12-07";
export const events:EconomicEvent[]=[
 {date:"2026-12-08",utc:"2026-12-08T03:30:00Z",currency:"AUD",name:"RBA monetary policy decision",provider:"Reserve Bank of Australia",url:"https://www.rba.gov.au/media-releases/2025/mr-25-02.html",impact:"High"},
 {date:"2026-12-09",utc:"2026-12-09T14:45:00Z",currency:"CAD",name:"Bank of Canada interest rate announcement",provider:"Bank of Canada",url:"https://www.bankofcanada.ca/2025/08/bank-canada-publishes-2026-schedule-policy-interest-rate-announcements-other-major-publications/",impact:"High"},
 {date:"2026-12-10",utc:"2026-12-10T13:30:00Z",currency:"USD",name:"Real earnings — November",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-17",utc:null,currency:"GBP",name:"Bank of England MPC announcement and minutes",provider:"Bank of England",url:"https://www.bankofengland.co.uk/news/2025/september/monetary-policy-committee-dates-for-2026",impact:"High"},
 {date:"2026-12-18",utc:null,currency:"JPY",name:"Bank of Japan monetary policy meeting — final day",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"High"},
 {date:"2026-12-18",utc:"2026-12-18T13:30:00Z",currency:"USD",name:"International transactions and investment position — Q3",provider:"BEA",url:bea,impact:"Medium"},
 {date:"2026-12-23",utc:"2026-12-22T23:50:00Z",currency:"JPY",name:"Bank of Japan October meeting minutes",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"Medium"},
 {date:"2026-12-28",utc:"2026-12-27T23:50:00Z",currency:"JPY",name:"Bank of Japan December summary of opinions",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"Medium"},

 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"GDP — Q3 second estimate",provider:"BEA",url:bea,impact:"High"},
 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"Personal income and outlays — October",provider:"BEA",url:bea,impact:"High"},
 {date:"2026-12-01",utc:"2026-12-01T15:00:00Z",currency:"USD",name:"JOLTS — October",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-04",utc:"2026-12-04T13:30:00Z",currency:"USD",name:"Employment situation — November (NFP)",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-08",utc:"2026-12-08T13:30:00Z",currency:"USD",name:"Productivity and costs — Q3 revision",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-08",utc:"2026-12-08T13:30:00Z",currency:"USD",name:"International trade — October",provider:"BEA",url:bea,impact:"Medium"},
 {date:"2026-12-09",utc:null,currency:"USD",name:"FOMC policy meeting — final day",provider:"Federal Reserve",url:fed,impact:"High"},
 {date:"2026-12-10",utc:"2026-12-10T13:30:00Z",currency:"USD",name:"CPI — November",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-15",utc:"2026-12-15T13:30:00Z",currency:"USD",name:"PPI — November",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-17",utc:null,currency:"EUR",name:"ECB monetary policy meeting — final day",provider:"ECB",url:ecb,impact:"High"},
 {date:"2026-12-17",utc:"2026-12-17T13:30:00Z",currency:"USD",name:"Import and export prices — November",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-23",utc:"2026-12-23T13:30:00Z",currency:"USD",name:"GDP — Q3 third estimate",provider:"BEA",url:bea,impact:"High"},
 {date:"2026-12-23",utc:"2026-12-23T13:30:00Z",currency:"USD",name:"Personal income and outlays — November",provider:"BEA",url:bea,impact:"High"},
];

export const CALENDAR_ZONES={UTC:"UTC","Asia/Karachi":"Pakistan (PKT)","Asia/Kuala_Lumpur":"Malaysia (MYT)","America/New_York":"New York"} as const;
export type CalendarZone=keyof typeof CALENDAR_ZONES;
export function calendarDate(now:Date,zone:CalendarZone){
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:zone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 return ["year","month","day"].map(t=>parts.find(p=>p.type===t)?.value).join("-");
}
export function eventStatus(event:EconomicEvent,now:Date):"scheduled"|"date-only"|"elapsed"{
 if(event.utc)return Date.parse(event.utc)>=now.getTime()?"scheduled":"elapsed";
 // Date-only meetings refer to the publisher's local date, not the viewer's zone.
 const publisherZone=({USD:"America/New_York",EUR:"Europe/Brussels",GBP:"Europe/London",JPY:"Asia/Tokyo",AUD:"Australia/Sydney",CAD:"America/Toronto"} as Record<string,string>)[event.currency]??"UTC";
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:publisherZone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 const today=["year","month","day"].map(t=>parts.find(p=>p.type===t)?.value).join("-");
 return event.date>=today?"date-only":"elapsed";
}
export function selectEconomicEvents(rows:EconomicEvent[],filters:{currency?:string;impact?:string;range:"upcoming"|"all"},now:Date){
 return rows.filter(e=>(!filters.currency||e.currency===filters.currency)&&(!filters.impact||e.impact===filters.impact)&&(filters.range==="all"||eventStatus(e,now)!=="elapsed")).sort((a,b)=>a.date.localeCompare(b.date)||(a.utc??"").localeCompare(b.utc??"")||a.name.localeCompare(b.name));
}

/** Curated schedule reminders; no release result or price prediction. */
export function upcomingEconomicReminders(rows:readonly EconomicEvent[],checked:string,now:Date){
 const verified=Date.parse(checked+"T00:00:00Z"),age=now.getTime()-verified;
 if(!Number.isFinite(age)||age<0||age>7*86400000)return [];
 return rows.filter(e=>{if(e.impact!=="High"||!e.utc)return false;const remaining=Date.parse(e.utc)-now.getTime();return remaining>0&&remaining<=30*60000;}).map(e=>({
  dedupe_key:"economic-reminder:"+e.provider+":"+e.currency+":"+e.name+":"+e.utc,
  title:(e.currency+" scheduled: "+e.name).slice(0,160),
  body:"High-impact schedule reminder: "+e.utc+" (UTC). Official source: "+e.provider+". Snapshot checked "+checked+". Release times may change; no actual result or price signal is implied.",
  category:"trading",link:"/dashboard/calendar",audience:{type:"market",market:"economic_data"},channels:["in_app"],status:"draft"
 }));
}

/** Stable identity shared with the legacy reminder and the user's explicit choices. */
export function economicEventKey(e:EconomicEvent){return "economic-reminder:"+e.provider+":"+e.currency+":"+e.name+":"+e.utc;}
export function personalEconomicCandidates(rows:readonly EconomicEvent[],checked:string,now:Date){
 const day=now.toISOString().slice(0,10),age=Date.parse(day)-Date.parse(checked);
 if(!Number.isFinite(age)||age<0||age>6*86400000)return [];
 return rows.filter(e=>e.utc&&Date.parse(e.utc)>now.getTime()&&Date.parse(e.utc)<=now.getTime()+60*60000);
}

export type CalendarWindow="all"|"today"|"tomorrow"|"week"|"next_week";
export const CALENDAR_CURRENCIES=["USD","EUR","AUD","CAD","GBP","JPY"] as const;
export function selectCalendarWindow(rows:EconomicEvent[],filters:{currency?:string;impact?:string;range:"upcoming"|"all";window:CalendarWindow;zone:CalendarZone},now:Date){
 const today=calendarDate(now,filters.zone),shift=(days:number)=>new Date(Date.parse(today+"T00:00:00Z")+days*86400000).toISOString().slice(0,10);
 const weekday=new Date(today+"T00:00:00Z").getUTCDay(),monday=-((weekday+6)%7);
 const bounds=filters.window==="today"?[today,today]:filters.window==="tomorrow"?[shift(1),shift(1)]:filters.window==="week"?[shift(monday),shift(monday+6)]:filters.window==="next_week"?[shift(monday+7),shift(monday+13)]:null;
 return selectEconomicEvents(rows,{currency:filters.currency,impact:filters.impact==="Medium"?undefined:filters.impact,range:bounds?"all":filters.range},now).filter(e=>{
  const d=e.utc?calendarDate(new Date(e.utc),filters.zone):e.date;
  return (!bounds||(d>=bounds[0]&&d<=bounds[1]))&&(filters.impact!=="Medium"||e.impact==="Medium"||e.impact==="High");
 }).sort((a,b)=>(a.utc?calendarDate(new Date(a.utc),filters.zone):a.date).localeCompare(b.utc?calendarDate(new Date(b.utc),filters.zone):b.date)||(a.utc??"").localeCompare(b.utc??"")||a.name.localeCompare(b.name));
}
