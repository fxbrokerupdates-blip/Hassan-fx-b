import {it,expect} from "vitest";
import {mergeSecondaryCalendar} from "../../src/lib/data/economic-secondary-display";
import {SMT_SOURCE_URL} from "../../src/lib/data/showmytrades-calendar";
import type {EconomicEvent} from "../../src/lib/data/economic-events";
const now=new Date("2026-12-09T12:00:00Z"),time="2026-12-09T13:30:00.000Z",generated=now.toISOString();
const official:EconomicEvent={date:"2026-12-09",utc:time,currency:"USD",name:"CPI November",provider:"BLS",url:"https://www.bls.gov",impact:"High",previous:{value:"official",source:"https://www.bls.gov"}};
const r={id:"fixture",name:"CPI November",currency:"USD",scheduledUtc:time,provider:"ShowMyTrades",source:SMT_SOURCE_URL,status:"scheduled",confidence:"official",impact:"high",confirmedCountdown:true,forecast:{value:"0.2%",source:SMT_SOURCE_URL},previous:{value:"secondary",source:SMT_SOURCE_URL},actual:{value:"bad",source:SMT_SOURCE_URL}};
it("adds only a missing forecast on an exact official match",()=>{
 const x=mergeSecondaryCalendar([official],[r],generated,now);
 expect(x.rows).toHaveLength(1);expect(x.rows[0].forecast?.value).toBe("0.2%");expect(x.rows[0].previous?.value).toBe("official");expect(x.rows[0].actual).toBeUndefined();expect(official.forecast).toBeUndefined();
});
it("supplements corroborated future schedules but never publishes secondary actuals",()=>{
 const x=mergeSecondaryCalendar([official],[{...r,currency:"EUR",confidence:"sources_agree",confirmedCountdown:false}],generated,now);
 expect(x.added).toBe(1);expect(x.rows[1].secondary).toBe(true);expect(x.rows[1].scheduleUnconfirmed).toBe(true);expect(x.rows[1].actual).toBeUndefined();
});
it("withholds stale, ambiguous, tentative, past and disagreeing schedules",()=>{
 expect(mergeSecondaryCalendar([official],[r],"2026-12-09T11:00:00Z",now).rows).toEqual([official]);
 const x=mergeSecondaryCalendar([official],[{...r,name:"Other"},{...r,currency:"EUR",status:"tentative"},{...r,currency:"EUR",confidence:"sources_disagree"},{...r,currency:"EUR",scheduledUtc:"2026-12-09T11:00:00Z"}],generated,now);
 expect(x.rows).toEqual([official]);expect(x.held).toBe(4);
});

it("shows only attributed delayed provider actuals and never replaces official evidence",()=>{
 const released={...r,scheduledUtc:"2026-12-09T11:00:00Z",currency:"EUR",actual:{value:"2.5%",source:SMT_SOURCE_URL}};
 const x=mergeSecondaryCalendar([official],[released],generated,now);
 expect(x.rows[1].actual?.value).toBe("2.5%");expect(x.rows[1].actualSecondary).toBe(true);
 const exact={...official,utc:released.scheduledUtc,actual:{value:"official",source:"https://www.bls.gov"}};
 const y=mergeSecondaryCalendar([exact],[{...released,currency:"USD"}],generated,now);
 expect(y.rows[0].actual?.value).toBe("official");expect(y.rows[0].actualSecondary).toBeUndefined();
});
it("keeps distinct secondary series at one timestamp with stable source IDs",()=>{
 const a={...r,currency:"EUR",name:"CPI MoM",impact:"medium"},b={...a,id:"other",name:"CPI YoY",impact:"low"};
 const x=mergeSecondaryCalendar([],[a,b],generated,now);
 expect(x.added).toBe(2);expect(x.rows.map(e=>e.impact)).toEqual(["Medium","Low"]);
});

it("does not merge different secondary IDs as an official match",()=>{const a={...r,currency:"EUR",forecast:undefined};const b={...a,id:"other",forecast:{value:"9%",source:SMT_SOURCE_URL}};const x=mergeSecondaryCalendar([],[a,b],generated,now);expect(x.added).toBe(1);expect(x.matched).toBe(0);expect(x.held).toBe(1);expect(x.rows[0].forecast).toBeUndefined();});
