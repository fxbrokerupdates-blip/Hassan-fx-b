import {describe,it,expect} from "vitest";
import {parseBeaCalendar,BEA_FEED,mergeCollectedEvents} from "../../src/lib/data/bls-calendar";
import {readFileSync} from "node:fs";
import {events} from "../../src/lib/data/economic-events";
const feed=readFileSync("tests/fixtures/bea-schedule-excerpt-2026-12.ics","utf8");
describe("BEA calendar source-format excerpt (not live transport)",()=>{
 it("parses actual official format, period and exact timestamps",()=>{
  const rows=parseBeaCalendar(feed);expect(rows).toHaveLength(4);
  expect(rows.map(r=>[r.name,r.reference,r.utc])).toEqual([
   ["International trade — October","2026-10","2026-12-08T13:30:00.000Z"],
   ["International transactions and investment position — Q3","2026-Q3","2026-12-18T13:30:00.000Z"],
   ["GDP — Q3 third estimate","2026-Q3","2026-12-23T13:30:00.000Z"],
   ["Personal income and outlays — November","2026-11","2026-12-23T13:30:00.000Z"]]);
  expect(rows.every(r=>r.provider==="BEA"&&r.uid.startsWith("bea:")&&r.url===BEA_FEED)).toBe(true);
  expect(mergeCollectedEvents(events,rows)).toHaveLength(events.length);
 });
 it("rejects inferred timezone and duplicate identities",()=>{
  expect(()=>parseBeaCalendar(feed.replace("20261208T133000Z","20261208T133000"))).toThrow();
  expect(()=>parseBeaCalendar(feed.replace("END:VCALENDAR",feed.split("BEGIN:VEVENT")[1].split("END:VEVENT")[0].replace(/^/,"BEGIN:VEVENT")+"END:VEVENT\r\nEND:VCALENDAR"))).toThrow();
 });
});
