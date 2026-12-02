export type EconomicEvent={date:string;utc:string|null;currency:string;name:string;provider:string;url:string;impact:"High"|"Medium"};
export const bls="https://www.bls.gov/schedule/2026/12_sched_list.htm",bea="https://www.bea.gov/news/schedule",fed="https://www.federalreserve.gov/monetarypolicy/fomccalendars.htm",ecb="https://www.ecb.europa.eu/press/calendars/mgcgc/html/index.en.html";
export const ECONOMIC_SCHEDULE_CHECKED="2026-12-02";
export const events:EconomicEvent[]=[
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
 const publisherZone=event.currency==="USD"?"America/New_York":event.currency==="EUR"?"Europe/Brussels":"UTC";
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:publisherZone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 const today=["year","month","day"].map(t=>parts.find(p=>p.type===t)?.value).join("-");
 return event.date>=today?"date-only":"elapsed";
}
export function selectEconomicEvents(rows:EconomicEvent[],filters:{currency?:string;impact?:string;range:"upcoming"|"all"},now:Date){
 return rows.filter(e=>(!filters.currency||e.currency===filters.currency)&&(!filters.impact||e.impact===filters.impact)&&(filters.range==="all"||eventStatus(e,now)!=="elapsed")).sort((a,b)=>a.date.localeCompare(b.date)||(a.utc??"").localeCompare(b.utc??"")||a.name.localeCompare(b.name));
}
