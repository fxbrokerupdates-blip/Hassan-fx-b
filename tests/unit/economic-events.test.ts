import {describe,it,expect} from "vitest";
import {eventStatus,selectEconomicEvents,calendarDate,upcomingEconomicReminders,type EconomicEvent} from "../../src/lib/data/economic-events";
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
