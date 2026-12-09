import {it,expect} from "vitest";
import {parseShowMyTradesCalendar,SMT_CALENDAR_URL} from "../../src/lib/data/showmytrades-calendar";
// Explicit opt-in: a single real provider request, not a fixture or a public relay.
it.runIf(process.env.FX_LIVE_SECONDARY_CALENDAR==="1")("validates real free calendar transport",async()=>{
 const start=Date.now();
 const response=await fetch(SMT_CALENDAR_URL,{headers:{Accept:"application/json"},signal:AbortSignal.timeout(15000),redirect:"error"});
 expect(response.status).toBe(200);
 const raw=await response.text();
 expect(raw.length).toBeLessThanOrEqual(2_000_000);
 const parsed=parseShowMyTradesCalendar(raw,new Date());
 expect(parsed.rows.length).toBeGreaterThan(0);
 console.log(JSON.stringify({transportMs:Date.now()-start,events:parsed.rows.length,currencies:[...new Set(parsed.rows.map(r=>r.currency))],impacts:[...new Set(parsed.rows.map(r=>r.impact))],forecasts:parsed.rows.filter(r=>r.forecast).length,actuals:parsed.rows.filter(r=>r.actual).length,generatedAt:parsed.generatedAt}));
},20000);
