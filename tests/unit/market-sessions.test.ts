import {describe,it,expect} from "vitest";
import {sessions,sessionStatus,countdown} from "../../src/lib/trading/sessions";
const ny=sessions[3],london=sessions[2],sydney=sessions[0];
describe("indicative local weekday FX sessions",()=>{
 it("uses New York summer and winter offsets",()=>{
  expect(sessionStatus(Date.parse("2026-07-06T12:00:00Z"),ny)).toEqual({open:true,nextChange:Date.parse("2026-07-06T21:00:00Z")});
  expect(sessionStatus(Date.parse("2026-12-07T12:00:00Z"),ny)).toEqual({open:false,nextChange:Date.parse("2026-12-07T13:00:00Z")});
 });
 it("skips London weekends and respects DST",()=>{
  expect(sessionStatus(Date.parse("2026-07-04T12:00:00Z"),london)).toEqual({open:false,nextChange:Date.parse("2026-07-06T07:00:00Z")});
 });
 it("handles Sydney crossing UTC midnight",()=>{
  expect(sessionStatus(Date.parse("2026-12-06T21:00:00Z"),sydney)).toEqual({open:true,nextChange:Date.parse("2026-12-07T06:00:00Z")});
 });
 it("closes precisely and counts multi-day intervals",()=>{
  expect(sessionStatus(Date.parse("2026-12-04T22:00:00Z"),ny)).toEqual({open:false,nextChange:Date.parse("2026-12-07T13:00:00Z")});
  expect(countdown(90061000)).toBe("25:01:01");
 });
});
