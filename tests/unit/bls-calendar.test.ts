import {describe,it,expect} from "vitest";
import {parseBlsCalendar,mergeCollectedEvents,officialReminderBatches,BLS_FEED} from "../../src/lib/data/bls-calendar";
const entry=(time:string,seq=0,status="CONFIRMED")=>["BEGIN:VEVENT","UID:cpi-nov-26","SEQUENCE:"+seq,"DTSTART;TZID=America/New_York:"+time,"SUMMARY:Consumer Price Index for November 2026","STATUS:"+status,"END:VEVENT"].join("\r\n");
const feed=(s:string)=>"BEGIN:VCALENDAR\r\n"+s+"\r\nEND:VCALENDAR\r\n";
describe("BLS subscription parser",()=>{
 it("converts Eastern winter and summer correctly",()=>{expect(parseBlsCalendar(feed(entry("20261210T083000")))[0].utc).toBe("2026-12-10T13:30:00.000Z");expect(parseBlsCalendar(feed(entry("20260710T083000")))[0].utc).toBe("2026-07-10T12:30:00.000Z");});
 it("retains explicit cancellation and merges the same curated release",()=>{const e=parseBlsCalendar(feed(entry("20261211T083000",2,"CANCELLED")))[0];expect(e.cancelled).toBe(true);expect(mergeCollectedEvents([{...e,date:"2026-12-10",url:BLS_FEED,cancelled:false}],[e])).toEqual([e]);});
 it("rejects malformed and duplicated input",()=>{expect(()=>parseBlsCalendar(feed(entry("20260230T083000")))).toThrow();expect(()=>parseBlsCalendar(feed(entry("20261210T083000")+"\r\n"+entry("20261211T083000")))).toThrow();expect(()=>parseBlsCalendar(feed(entry("20261101T013000")))).toThrow();expect(()=>parseBlsCalendar("error")).toThrow();});
});

it("withholds tentative exact times and never enriches them with an actual",()=>{const confirmed=parseBlsCalendar(feed(entry("20261210T083000")))[0];const tentative=parseBlsCalendar(feed(entry("20261210T083000",1,"TENTATIVE")))[0];expect(tentative.utc).toBeNull();expect(tentative.cancelled).toBe(false);expect(mergeCollectedEvents([{...confirmed,actual:{value:"fixture",source:BLS_FEED}}],[tentative])[0].actual).toBeUndefined();});

it("uses only fresh confirmed collected reminders and suppresses moved or cancelled fallback",()=>{
 const now=new Date("2026-12-10T13:00:00Z");const c=parseBlsCalendar(feed(entry("20261210T083000")))[0];const curated=[{...c}];const checkedAt="2026-12-10T12:00:00Z";const health=[{source:"BLS",lastSuccess:checkedAt,status:"success"}];
 const batch=(record:typeof c&{checkedAt:string},h=health)=>officialReminderBatches(curated,"2026-12-10",[record],h,now).flatMap(x=>x.rows);
 expect(batch({...c,checkedAt})).toEqual([{...c,checkedAt}]);expect(batch({...c,checkedAt,cancelled:true})).toEqual([]);expect(batch({...c,checkedAt,utc:null})).toEqual([]);expect(batch({...c,checkedAt:"2026-12-08T12:00:00Z"})).toEqual([]);expect(batch({...c,checkedAt},[{...health[0],status:"failed"}])).toEqual([]);expect(batch({...c,checkedAt,utc:"2026-12-11T13:30:00Z",date:"2026-12-11"})).toEqual([]);
});
