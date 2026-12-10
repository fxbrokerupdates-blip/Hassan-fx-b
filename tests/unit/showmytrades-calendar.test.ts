import {describe,it,expect} from "vitest";
import {parseShowMyTradesCalendar,SMT_SOURCE_URL} from "../../src/lib/data/showmytrades-calendar";
const now=new Date("2026-12-09T12:00:00Z");
const event={id:"fixture-1",ts:Date.parse("2026-12-09T13:30:00Z")/1000,time:"2026-12-09T13:30:00Z",currency:"USD",impact:"high",title:"Fixture event",forecast:"0.3%",previous:"0.2%",actual:"",status:"scheduled",confidence:"official",period:"2026-11",moved_from:""};
const body=(events:unknown[],extra:Record<string,unknown>={})=>JSON.stringify({server_time:now.getTime()/1000,server_time_iso:now.toISOString(),generated_at:now.toISOString(),count:events.length,events,...extra});
describe("candidate secondary economic calendar",()=>{
 it("preserves provenance and does not invent missing values",()=>{
  const row=parseShowMyTradesCalendar(body([event]),now).rows[0];
  expect(row.forecast).toEqual({value:"0.3%",source:SMT_SOURCE_URL});
  expect(row.actual).toBeUndefined();
  expect(row.confirmedCountdown).toBe(true);
 });
 it("withholds confirmed countdown for tentative, unverified and holiday events",()=>{
  for(const e of [{...event,status:"tentative"},{...event,confidence:"sources_agree"},{...event,impact:"holiday"}])expect(parseShowMyTradesCalendar(body([e]),now).rows[0].confirmedCountdown).toBe(false);
 });
 it("rejects duplicate ids, timestamp conflicts and future actual values",()=>{
  for(const events of [[event,event],[{...event,ts:0}],[{...event,actual:"0.5%"}],[{...event,currency:"INVALID"}]])expect(()=>parseShowMyTradesCalendar(body(events),now)).toThrow();
 });
 it("rejects invalid clock, stale snapshots and incorrect event count",()=>{
  for(const extra of [{server_time:0},{generated_at:"2026-12-09T11:00:00Z"},{count:99}])expect(()=>parseShowMyTradesCalendar(body([event],extra),now)).toThrow();
 });
});
