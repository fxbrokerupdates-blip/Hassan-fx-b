export type EconomicEvent={date:string;utc:string|null;currency:string;name:string;provider:string;url:string;impact:"High"|"Medium"|"Low";cancelled?:boolean;actual?:{value:string;source:string};previous?:{value:string;source:string};revisedPrevious?:{value:string;source:string};forecast?:{value:string;source:string};secondary?:boolean;actualSecondary?:boolean;secondaryId?:string;scheduleUnconfirmed?:boolean};
export const bls="https://www.bls.gov/schedule/2026/12_sched_list.htm",bea="https://www.bea.gov/news/schedule",fed="https://www.federalreserve.gov/monetarypolicy/fomccalendars.htm",ecb="https://www.ecb.europa.eu/press/calendars/mgcgc/html/index.en.html";
export const ECONOMIC_SCHEDULE_CHECKED="2026-12-02";
// Published schedule references reviewed on 2026-12-07; cached source versions may lag.
// Do not advance the reminder freshness date without a confirmed current source.
export const SCHEDULE_REFERENCE_REVIEWED="2026-12-07";
export const events:EconomicEvent[]=[
 {date:"2026-12-10",utc:"2026-12-10T08:30:00Z",currency:"CHF",name:"SNB monetary policy assessment",provider:"Swiss National Bank",url:"https://www.snb.ch/en/services-events/digital-services/event-schedule",impact:"High"},
 {date:"2026-12-11",utc:"2026-12-11T08:00:00Z",currency:"CHF",name:"Direct investment — 2025",provider:"Swiss National Bank",url:"https://www.snb.ch/en/services-events/digital-services/event-schedule",impact:"Low"},
 {date:"2026-12-09",utc:"2026-12-09T01:00:00Z",currency:"NZD",name:"RBNZ monetary policy statement and OCR",provider:"Reserve Bank of New Zealand",url:"https://www.rbnz.govt.nz/news-and-events/how-we-release-information/ocr-decision-dates-and-financial-stability-report-dates-to-feb-2028",impact:"High",actual:{value:"3.00%",source:"https://www.rbnz.govt.nz/news-and-events/news/2026/12/ocr-increased-by-25-basis-points-to-3-percent"},previous:{value:"2.75%",source:"https://www.rbnz.govt.nz/news-and-events/news/2026/12/ocr-increased-by-25-basis-points-to-3-percent"}},
 {date:"2026-11-09",utc:"2026-11-09T01:30:00Z",currency:"CNY",name:"CPI — October (year on year)",provider:"National Bureau of Statistics of China",url:"https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965795.html",impact:"High",actual:{value:"0.7%",source:"https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965795.html"},previous:{value:"0.9%",source:"https://www.stats.gov.cn/xxgk/jd/sjjd2020/202611/t20261109_1965796.html"}},
 {date:"2026-12-09",utc:"2026-12-09T01:30:00Z",currency:"CNY",name:"CPI — November (year on year)",provider:"National Bureau of Statistics of China",url:"https://www.stats.gov.cn/english/PressRelease/ReleaseCalendar/202512/t20251226_1962154.html",impact:"High",actual:{value:"0.6%",source:"https://www.stats.gov.cn/sj/zxfb/202612/t20261209_1966050.html"},previous:{value:"0.7%",source:"https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965795.html"}},
 {date:"2026-12-09",utc:"2026-12-09T01:30:00Z",currency:"CNY",name:"Industrial producer price index — November (year on year)",provider:"National Bureau of Statistics of China",url:"https://www.stats.gov.cn/english/PressRelease/ReleaseCalendar/202512/t20251226_1962154.html",impact:"Medium",actual:{value:"5.3%",source:"https://www.stats.gov.cn/sj/zxfb/202612/t20261209_1966049.html"},previous:{value:"5.7%",source:"https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965794.html"}},
 {date:"2026-12-15",utc:"2026-12-15T02:00:00Z",currency:"CNY",name:"National economic performance — November",provider:"National Bureau of Statistics of China",url:"https://www.stats.gov.cn/english/PressRelease/ReleaseCalendar/202512/t20251226_1962154.html",impact:"High"},
 {date:"2026-12-31",utc:"2026-12-31T01:30:00Z",currency:"CNY",name:"Purchasing managers’ index — December",provider:"National Bureau of Statistics of China",url:"https://www.stats.gov.cn/english/PressRelease/ReleaseCalendar/202512/t20251226_1962154.html",impact:"High"},
 {date:"2026-12-08",utc:"2026-12-08T03:30:00Z",currency:"AUD",name:"RBA monetary policy decision",provider:"Reserve Bank of Australia",url:"https://www.rba.gov.au/media-releases/2026/mr-26-33.html",impact:"High",actual:{value:"4.85%",source:"https://www.rba.gov.au/speeches/2026/mc-gov-2026-12-08.html"},previous:{value:"4.85%",source:"https://www.rba.gov.au/media-releases/2026/mr-26-30.html"}},
 {date:"2026-12-09",utc:"2026-12-09T14:45:00Z",currency:"CAD",name:"Bank of Canada interest rate announcement",provider:"Bank of Canada",url:"https://www.bankofcanada.ca/2026/12/fad-press-release-2026-12-09/",impact:"High",actual:{value:"2.75%",source:"https://www.bankofcanada.ca/2026/12/fad-press-release-2026-12-09/"},previous:{value:"2.50%",source:"https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/"}},
 {date:"2026-12-10",utc:"2026-12-10T13:30:00Z",currency:"USD",name:"Real earnings — November",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-17",utc:null,currency:"GBP",name:"Bank of England MPC announcement and minutes",provider:"Bank of England",url:"https://www.bankofengland.co.uk/news/2025/september/monetary-policy-committee-dates-for-2026",impact:"High"},
 {date:"2026-12-18",utc:null,currency:"JPY",name:"Bank of Japan monetary policy meeting — final day",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"High"},
 {date:"2026-12-18",utc:"2026-12-18T13:30:00Z",currency:"USD",name:"International transactions and investment position — Q3",provider:"BEA",url:bea,impact:"Medium"},
 {date:"2026-12-23",utc:"2026-12-22T23:50:00Z",currency:"JPY",name:"Bank of Japan October meeting minutes",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"Medium"},
 {date:"2026-12-28",utc:"2026-12-27T23:50:00Z",currency:"JPY",name:"Bank of Japan December summary of opinions",provider:"Bank of Japan",url:"https://www.boj.or.jp/en/mopo/mpmsche_minu/index.htm",impact:"Medium"},

 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"GDP — Q3 second estimate",provider:"BEA",url:bea,impact:"High",actual:{value:"4.3% annualized",source:"https://www.bea.gov/news/2026/gdp-second-estimate-and-corporate-profits-3rd-quarter-2026"},previous:{value:"3.4% annualized",source:"https://www.bea.gov/news/2026/gdp-advance-estimate-3rd-quarter-2026"}},
 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"Personal income and outlays — October",provider:"BEA",url:bea,impact:"High"},
 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"PCE price index — October (year on year)",provider:"BEA",url:bea,impact:"High",actual:{value:"3.8%",source:"https://www.bea.gov/news/2026/personal-income-and-outlays-october-2026"},previous:{value:"3.6%",source:"https://www.bea.gov/news/2026/personal-income-and-outlays-september-2026"}},
 {date:"2026-11-25",utc:"2026-11-25T13:30:00Z",currency:"USD",name:"Core PCE price index — October (year on year)",provider:"BEA",url:bea,impact:"High",actual:{value:"3.3%",source:"https://www.bea.gov/data/personal-consumption-expenditures-price-index-excluding-food-and-energy"}},
 {date:"2026-12-01",utc:"2026-12-01T15:00:00Z",currency:"USD",name:"JOLTS — October",provider:"BLS",url:bls,impact:"High"},
 {date:"2027-01-08",utc:"2027-01-08T13:30:00Z",currency:"USD",name:"Employment situation — December (NFP)",provider:"BLS",url:"https://www.bls.gov/schedule/news_release/empsit.htm",impact:"High"},
 {date:"2026-12-04",utc:"2026-12-04T13:30:00Z",currency:"USD",name:"Unemployment rate — November",provider:"BLS",url:"https://www.bls.gov/news.release/archives/empsit_12042026.htm",impact:"High",actual:{value:"4.0%",source:"https://www.bls.gov/news.release/archives/empsit_12042026.htm"}},
 {date:"2026-12-04",utc:"2026-12-04T13:30:00Z",currency:"USD",name:"Employment situation — November (NFP)",provider:"BLS",url:bls,impact:"High",actual:{value:"-6,000",source:"https://www.bls.gov/news.release/archives/empsit_12042026.htm"},previous:{value:"+165,000",source:"https://www.bls.gov/news.release/archives/empsit_11062026.htm"},revisedPrevious:{value:"+144,000",source:"https://www.bls.gov/news.release/archives/empsit_12042026.htm"}},
 {date:"2026-12-08",utc:"2026-12-08T13:30:00Z",currency:"USD",name:"Productivity and costs — Q3 revision",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-08",utc:"2026-12-08T13:30:00Z",currency:"USD",name:"International trade — October",provider:"BEA",url:bea,impact:"Medium"},
 {date:"2026-12-09",utc:null,currency:"USD",name:"FOMC policy meeting — final day",provider:"Federal Reserve",url:fed,impact:"High",actual:{value:"4.00–4.25%",source:"https://www.federalreserve.gov/newsevents/pressreleases/monetary20261209a.htm"},previous:{value:"3.75–4.00%",source:"https://www.federalreserve.gov/newsevents/pressreleases/monetary20261028a.htm"}},
 {date:"2026-12-10",utc:"2026-12-10T13:30:00Z",currency:"USD",name:"CPI — November",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-15",utc:"2026-12-15T13:30:00Z",currency:"USD",name:"PPI — November",provider:"BLS",url:bls,impact:"High"},
 {date:"2026-12-17",utc:null,currency:"EUR",name:"ECB monetary policy meeting — final day",provider:"ECB",url:ecb,impact:"High"},
 {date:"2026-12-17",utc:"2026-12-17T13:30:00Z",currency:"USD",name:"Import and export prices — November",provider:"BLS",url:bls,impact:"Medium"},
 {date:"2026-12-23",utc:"2026-12-23T13:30:00Z",currency:"USD",name:"GDP — Q3 third estimate",provider:"BEA",url:bea,impact:"High"},
 {date:"2026-12-23",utc:"2026-12-23T13:30:00Z",currency:"USD",name:"Personal income and outlays — November",provider:"BEA",url:bea,impact:"High"},
];

export const CALENDAR_ZONES={UTC:"UTC","Asia/Karachi":"Pakistan (PKT)","Asia/Kuala_Lumpur":"Malaysia (MYT)","America/New_York":"New York","Europe/London":"London","Europe/Zurich":"Zurich","Europe/Paris":"Central Europe","Asia/Tokyo":"Tokyo","Asia/Shanghai":"China","Australia/Sydney":"Sydney","Pacific/Auckland":"Auckland","America/Toronto":"Toronto"} as const;
export type CalendarZone=keyof typeof CALENDAR_ZONES;
export function calendarDate(now:Date,zone:CalendarZone){
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:zone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 return ["year","month","day"].map(t=>parts.find(p=>p.type===t)?.value).join("-");
}
export function eventStatus(event:EconomicEvent,now:Date):"scheduled"|"date-only"|"elapsed"|"cancelled"{
 if(event.cancelled)return "cancelled";
 if(event.utc)return Date.parse(event.utc)>=now.getTime()?"scheduled":"elapsed";
 // Date-only meetings refer to the publisher's local date, not the viewer's zone.
 const publisherZone=({USD:"America/New_York",EUR:"Europe/Brussels",GBP:"Europe/London",JPY:"Asia/Tokyo",AUD:"Australia/Sydney",CAD:"America/Toronto",CHF:"Europe/Zurich",NZD:"Pacific/Auckland",CNY:"Asia/Shanghai"} as Record<string,string>)[event.currency]??"UTC";
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:publisherZone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 const today=["year","month","day"].map(t=>parts.find(p=>p.type===t)?.value).join("-");
 return event.date>=today?"date-only":"elapsed";
}
export function selectEconomicEvents(rows:EconomicEvent[],filters:{currency?:string;impact?:string;range:"upcoming"|"all"},now:Date){
 return rows.filter(e=>(!filters.currency||e.currency===filters.currency)&&(!filters.impact||e.impact===filters.impact)&&(filters.range==="all"||!["elapsed","cancelled"].includes(eventStatus(e,now)))).sort((a,b)=>a.date.localeCompare(b.date)||(a.utc??"").localeCompare(b.utc??"")||a.name.localeCompare(b.name));
}

/** Curated schedule reminders; no release result or price prediction. */
export function upcomingEconomicReminders(rows:readonly EconomicEvent[],checked:string,now:Date){
 const verified=Date.parse(checked+"T00:00:00Z"),age=now.getTime()-verified;
 if(!Number.isFinite(age)||age<0||age>7*86400000)return [];
 return rows.filter(e=>{if(e.cancelled||e.secondary||e.scheduleUnconfirmed||e.impact!=="High"||!e.utc)return false;const remaining=Date.parse(e.utc)-now.getTime();return remaining>0&&remaining<=30*60000;}).map(e=>({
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
 return rows.filter(e=>!e.cancelled&&!e.secondary&&!e.scheduleUnconfirmed&&e.impact!=="Low"&&e.utc&&Date.parse(e.utc)>now.getTime()&&Date.parse(e.utc)<=now.getTime()+60*60000);
}

export type CalendarWindow="all"|"yesterday"|"today"|"tomorrow"|"last_week"|"week"|"next_week"|"month"|"next_month"|"custom";
export const CALENDAR_IMPACTS=["High","Medium","Low"] as const;
export function calendarSelection<T extends string>(raw:string|string[]|undefined,allowed:readonly T[]):T[]{const values=Array.isArray(raw)?raw:raw?[raw]:[];return allowed.filter(v=>values.includes(v));}
export const CALENDAR_CURRENCIES=["USD","EUR","AUD","CAD","GBP","JPY","CHF","NZD","CNY"] as const;
export function selectCalendarWindow(rows:EconomicEvent[],filters:{currency?:string;impact?:string;range:"upcoming"|"all";currencies?:readonly string[];impacts?:readonly string[];window:CalendarWindow;zone:CalendarZone;from?:string;to?:string},now:Date){
 const today=calendarDate(now,filters.zone),shift=(days:number)=>new Date(Date.parse(today+"T00:00:00Z")+days*86400000).toISOString().slice(0,10);
 const weekday=new Date(today+"T00:00:00Z").getUTCDay(),monday=-((weekday+6)%7);
 const valid=(d:string|undefined)=>!!d&&/^\d{4}-\d{2}-\d{2}$/.test(d)&&Number.isFinite(Date.parse(d))&&new Date(d+"T00:00:00Z").toISOString().slice(0,10)===d;
 if(filters.window==="custom"&&(!valid(filters.from)||!valid(filters.to)||filters.from!>filters.to!))return [];
 const monthStart=(offset:number)=>{const d=new Date(today+"T00:00:00Z");return new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth()+offset,1)).toISOString().slice(0,10);};
 const monthEnd=(offset:number)=>new Date(Date.parse(monthStart(offset+1))-86400000).toISOString().slice(0,10);
 const bounds=filters.window==="custom"?[filters.from!,filters.to!]:filters.window==="yesterday"?[shift(-1),shift(-1)]:filters.window==="today"?[today,today]:filters.window==="tomorrow"?[shift(1),shift(1)]:filters.window==="last_week"?[shift(monday-7),shift(monday-1)]:filters.window==="week"?[shift(monday),shift(monday+6)]:filters.window==="next_week"?[shift(monday+7),shift(monday+13)]:filters.window==="month"?[monthStart(0),monthEnd(0)]:filters.window==="next_month"?[monthStart(1),monthEnd(1)]:null;
 return selectEconomicEvents(rows,{currency:filters.currencies===undefined?filters.currency:undefined,impact:filters.impacts!==undefined||filters.impact==="Medium"||filters.impact==="Low"?undefined:filters.impact,range:bounds?"all":filters.range},now).filter(e=>{
  const d=e.utc?calendarDate(new Date(e.utc),filters.zone):e.date;
  return (!bounds||(d>=bounds[0]&&d<=bounds[1]))&&(filters.currencies===undefined||filters.currencies.includes(e.currency))&&(filters.impacts!==undefined?filters.impacts.includes(e.impact):(filters.impact!=="Medium"||e.impact==="Medium"||e.impact==="High"));
 }).sort((a,b)=>(a.utc?calendarDate(new Date(a.utc),filters.zone):a.date).localeCompare(b.utc?calendarDate(new Date(b.utc),filters.zone):b.date)||(a.utc??"").localeCompare(b.utc??"")||a.name.localeCompare(b.name));
}
