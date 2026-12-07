import {describe,it,expect} from "vitest";
import {newsSourceHealth,type NewsSourceHealthInput} from "@/lib/data/news-source-health";
const now=Date.parse("2026-12-07T12:00:00Z");
const base:NewsSourceHealthInput={enabled:true,collection_permitted:true,consecutive_failures:0,last_error:null,last_success_at:"2026-12-07T11:45:00Z",next_run_at:"2026-12-07T12:15:00Z",refresh_minutes:30};
describe("per-source news health",()=>{
 it("distinguishes healthy, delayed, stale and invalid dates",()=>{
  expect(newsSourceHealth(base,now)).toBe("Healthy");
  expect(newsSourceHealth({...base,last_success_at:"2026-12-07T11:00:00Z"},now)).toBe("Delayed");
  expect(newsSourceHealth({...base,last_success_at:"2026-12-07T09:00:00Z"},now)).toBe("Stale");
  expect(newsSourceHealth({...base,last_success_at:"invalid"},now)).toBe("Under review");
  expect(newsSourceHealth({...base,last_success_at:null},now)).toBe("Under review");
 });
 it("distinguishes disabled, forbidden and circuit-breaker-paused feeds",()=>{
  expect(newsSourceHealth({...base,enabled:false},now)).toBe("Disabled");
  expect(newsSourceHealth({...base,collection_permitted:false},now)).toBe("Configuration required");
  expect(newsSourceHealth({...base,enabled:false,consecutive_failures:3,last_error:"HTTP fetch failed: 403"},now)).toBe("Unavailable");
  expect(newsSourceHealth({...base,consecutive_failures:1,last_error:"HTTP 429"},now)).toBe("Unavailable");
 });
});
