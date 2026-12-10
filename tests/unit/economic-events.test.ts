import {describe,it,expect} from "vitest";
import {eventStatus,selectEconomicEvents,selectCalendarWindow,calendarDate,calendarSelection,CALENDAR_IMPACTS,events,upcomingEconomicReminders,personalEconomicCandidates,type EconomicEvent} from "../../src/lib/data/economic-events";
const meeting:EconomicEvent={date:"2026-12-09",utc:null,currency:"USD",name:"Fixture meeting",provider:"Fixture",url:"https://example.invalid",impact:"High"};
const release:EconomicEvent={...meeting,utc:"2026-12-09T13:30:00Z",name:"Fixture release",impact:"Medium"};
describe("economic schedule selection",()=>{
 it("keeps a date-only US meeting visible until the publisher's local day ends",()=>{
  expect(eventStatus(meeting,new Date("2026-12-10T04:59:59Z"))).toBe("date-only");
  expect(eventStatus(meeting,new Date("2026-12-10T05:00:00Z"))).toBe("elapsed");
 });
 it("filters timed events at the exact UTC boundary",()=>{
  expect(eventStatus(release,new Date("2026-12-09T13:30:00Z"))).toBe("scheduled");
  expect(eventStatus(release,new Date("2026-12-09T13:30:01Z"))).toBe("elapsed");
 });
 it("retains elapsed schedule rows in all mode and applies filters",()=>{
  const now=new Date("2026-12-10T12:00:00Z");
  expect(selectEconomicEvents([release,meeting],{range:"upcoming"},now)).toEqual([]);
  expect(selectEconomicEvents([release,meeting],{range:"all",impact:"High"},now)).toEqual([meeting]);
  expect(selectEconomicEvents([release,meeting],{range:"all",currency:"EUR"},now)).toEqual([]);
 });
 it("uses local dates across UTC day boundaries",()=>{
  const now=new Date("2026-12-09T18:00:00Z");
  expect(calendarDate(now,"Asia/Kuala_Lumpur")).toBe("2026-12-10");
  expect(calendarDate(now,"America/New_York")).toBe("2026-12-09");
 });
});

describe("economic reminders",()=>{
 const high={...release,impact:"High" as const};
 it("selects only timed future high-impact events in the 30-minute window",()=>{
 const now=new Date("2026-12-09T13:00:00Z");const notices=upcomingEconomicReminders([high,meeting,release],"2026-12-09",now);
 expect(notices).toHaveLength(1);expect(notices[0].audience).toEqual({type:"market",market:"economic_data"});expect(notices[0].channels).toEqual(["in_app"]);
 expect(upcomingEconomicReminders([high],"2026-12-09",new Date("2026-12-09T12:59:59Z"))).toEqual([]);
 expect(upcomingEconomicReminders([high],"2026-12-09",new Date("2026-12-09T13:30:00Z"))).toEqual([]);
 });
 it("rejects stale, invalid and future checks and keeps stable dedupe identity",()=>{
 const now=new Date("2026-12-09T13:00:00Z");for(const day of ["2026-12-01","invalid","2026-12-10"])expect(upcomingEconomicReminders([high],day,now)).toEqual([]);
 expect(upcomingEconomicReminders([high],"2026-12-09",now)[0].dedupe_key).toBe(upcomingEconomicReminders([high],"2026-12-09",new Date("2026-12-09T13:15:00Z"))[0].dedupe_key);
 });
});

it("keeps next week Monday to Sunday in the selected timezone with cumulative medium impact",()=>{
 const now=new Date("2026-12-07T04:00:00Z");
 const rows=selectCalendarWindow(events,{range:"upcoming",window:"next_week",zone:"Asia/Kuala_Lumpur",impact:"Medium"},now);
 expect(rows.some(e=>e.currency==="JPY")).toBe(true);
 expect(rows.some(e=>e.currency==="GBP")).toBe(true);
 expect(rows.every(e=>{const d=e.utc?calendarDate(new Date(e.utc),"Asia/Kuala_Lumpur"):e.date;return d>="2026-12-14"&&d<="2026-12-20"})).toBe(true);
 expect(rows.some(e=>e.impact==="High")).toBe(true);
 expect(rows.some(e=>e.impact==="Medium")).toBe(true);
});
it("uses Japan publisher midnight for date-only events and preserves UTC conversion",()=>{
 const jp=events.find(e=>e.currency==="JPY"&&e.utc===null)!;
 expect(eventStatus(jp,new Date("2026-12-18T14:59:59Z"))).toBe("date-only");
 expect(eventStatus(jp,new Date("2026-12-18T15:00:00Z"))).toBe("elapsed");
 expect(events.find(e=>e.currency==="AUD")?.utc).toBe("2026-12-08T03:30:00Z");
 expect(events.find(e=>e.currency==="CAD")?.utc).toBe("2026-12-09T14:45:00Z");
});

it("supports strict custom and yesterday windows, nine currencies and cumulative low impact",()=>{
 const now=new Date("2026-12-10T05:00:00Z");
 const opts={range:"all" as const,zone:"Asia/Kuala_Lumpur" as const};
 const yesterday=selectCalendarWindow(events,{...opts,window:"yesterday"},now);
 expect(yesterday.some(e=>e.currency==="NZD")).toBe(true);
 expect(selectCalendarWindow(events,{...opts,window:"custom",from:"2026-02-30",to:"2026-12-31"},now)).toEqual([]);
 const low=selectCalendarWindow(events,{...opts,window:"custom",from:"2026-12-09",to:"2026-12-11",impact:"Low"},now);
 expect(new Set(low.map(e=>e.impact))).toEqual(new Set(["High","Medium","Low"]));
 expect(calendarDate(new Date("2026-07-01T04:30:00Z"),"America/New_York")).toBe("2026-07-01");
 expect(calendarDate(new Date("2026-12-01T04:30:00Z"),"America/New_York")).toBe("2026-11-30");
 expect(events.find(e=>e.name==="CPI — October (year on year)")?.actual?.value).toBe("0.7%");
});

it("supports exact independent impact and currency selections, including empty sets",()=>{
 const low={...release,impact:"Low" as const,currency:"EUR"};
 const now=new Date("2026-12-09T00:00:00Z");
 const opts={range:"all" as const,window:"all" as const,zone:"UTC" as const};
 const rows=[meeting,release,low];
 expect(selectCalendarWindow(rows,{...opts,impacts:["Medium"]},now)).toEqual([release]);
 expect(selectCalendarWindow(rows,{...opts,impacts:["Low"]},now)).toEqual([low]);
 expect(selectCalendarWindow(rows,{...opts,impacts:["High","Low"],currencies:["USD","EUR"]},now)).toEqual([meeting,low]);
 expect(selectCalendarWindow(rows,{...opts,impacts:[]},now)).toEqual([]);
 expect(selectCalendarWindow(rows,{...opts,currencies:[]},now)).toEqual([]);
 expect(calendarSelection(["Low","High","Low","invalid"],CALENDAR_IMPACTS)).toEqual(["High","Low"]);
});
it("handles next month and last week across year and leap-month boundaries",()=>{
 const row=(date:string)=>({...meeting,date});
 const opts={range:"all" as const,zone:"UTC" as const};
 expect(selectCalendarWindow([row("2027-01-01"),row("2027-01-31"),row("2027-02-01")],{...opts,window:"next_month"},new Date("2026-12-31T12:00:00Z")).map(e=>e.date)).toEqual(["2027-01-01","2027-01-31"]);
 expect(selectCalendarWindow([row("2028-02-29"),row("2028-03-01")],{...opts,window:"month"},new Date("2028-02-01T12:00:00Z")).map(e=>e.date)).toEqual(["2028-02-29"]);
 expect(selectCalendarWindow([row("2026-12-28"),row("2027-01-03"),row("2027-01-04")],{...opts,window:"last_week"},new Date("2027-01-04T12:00:00Z")).map(e=>e.date)).toEqual(["2026-12-28","2027-01-03"]);
});

it("preserves exact dated policy releases and correct prior GDP vintage",()=>{
 const rba=events.find(e=>e.name==="RBA monetary policy decision");expect(rba?.actual?.value).toBe("4.85%");expect(rba?.previous?.value).toBe("4.85%");
 const cad=events.find(e=>e.name==="Bank of Canada interest rate announcement");expect(cad?.actual?.value).toBe("2.75%");expect(cad?.previous?.value).toBe("2.50%");
 const gdp=events.find(e=>e.name==="GDP — Q3 second estimate");expect(gdp?.actual?.value).toBe("4.3% annualized");expect(gdp?.previous?.value).toBe("3.4% annualized");
 const fed=events.find(e=>e.name==="FOMC policy meeting — final day");expect(fed?.actual?.value).toBe("4.00–4.25%");expect(fed?.previous?.value).toBe("3.75–4.00%");
});

it("excludes secondary, tentative and unsupported low impact notification candidates",()=>{
 const now=new Date("2026-12-09T13:00:00Z"),high={...release,impact:"High" as const};const candidates=[high,{...high,secondary:true},{...high,scheduleUnconfirmed:true},{...high,impact:"Low" as const}];
 expect(upcomingEconomicReminders(candidates,"2026-12-09",now)).toHaveLength(1);expect(personalEconomicCandidates(candidates,"2026-12-09",now)).toEqual([high]);
});
