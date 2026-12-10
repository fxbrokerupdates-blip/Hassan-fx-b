import {describe,it,expect} from "vitest";
import {rateSnapshots,crossRate,crossChange,currencyStrength,positioning,cotSnapshots,observationStatus,observationLabel,contractCount,type Cot} from "../../src/lib/data/market-metrics";
const rates={EUR:1,USD:1.1,GBP:.8,JPY:150,CHF:.9,CAD:1.5,AUD:1.6,NZD:1.8};
const prev={period:"2026-11-23",rates};
const curr={period:"2026-11-24",rates:{...rates,USD:1.2}};
describe("market reference calculations",()=>{
 it("calculates quotes and reciprocal correctly",()=>{expect(crossRate(curr,"EUR","USD")).toBe(1.2);expect(crossRate(curr,"USD","EUR")).toBeCloseTo(1/1.2);expect(crossChange(curr,prev,"EUR","USD")).toBeCloseTo(9.090909);});
 it("recognizes weakening USD rather than rising EUR/USD as USD strength",()=>{const r=currencyStrength(curr,prev);expect(r.at(-1)?.currency).toBe("USD");expect(r.at(-1)?.strength).toBeLessThan(0);});
 it("does not treat an incomplete day as a complete FX basket",()=>{expect(rateSnapshots([{currency:"USD",period:"2026-11-24",units_per_eur:1.2}])).toEqual([]);});
 it("keeps unchanged currency strength neutral",()=>{for(const r of currencyStrength(prev,prev))expect(r.strength).toBeCloseTo(0);});
 it("reports net contracts and directional percentage excluding spreads",()=>{expect(positioning(75,25)).toEqual({net:50,longPercent:75});expect(positioning(0,0)?.longPercent).toBeNull();expect(positioning(null,5)).toBeNull();});
});

describe("market observation integrity",()=>{
 const asOf=new Date("2026-12-02T12:00:00Z");
 const basket=(period:string)=>Object.entries(rates).filter(([currency])=>currency!=="EUR").map(([currency,units_per_eur])=>({currency,units_per_eur,period}));
 const cot=(period:string):Cot[]=>Object.keys(rates).filter(currency=>currency!=="USD").map(currency=>({currency,period,open_interest:1000,asset_long:75,asset_short:25,leveraged_long:20,leveraged_short:80}));
 it("rejects future and impossible calendar dates",()=>{
  expect(rateSnapshots([...basket("2026-12-03"),...basket("2026-11-31"),...basket("2026-12-01")],asOf).map(x=>x.period)).toEqual(["2026-12-01"]);
 });
 it("rejects an entire conflicted or corrupt FX basket and retains previous complete days",()=>{
  const latest=basket("2026-12-02");
  expect(rateSnapshots([...latest,{...latest[0],units_per_eur:99},...basket("2026-12-01")],asOf).map(x=>x.period)).toEqual(["2026-12-01"]);
  expect(rateSnapshots([...latest,{...latest[0],units_per_eur:0}],asOf)).toEqual([]);
  expect(rateSnapshots([...latest,latest[0]],asOf)).toHaveLength(1);
 });
 it("labels old observations without describing recent snapshots as live prices",()=>{
  expect(observationStatus("2026-11-29",3,asOf)).toBe("recent");
  expect(observationStatus("2026-11-28",3,asOf)).toBe("historical");
  expect(observationStatus("2026-12-03",3,asOf)).toBe("unavailable");
  expect(observationLabel("2026-12-01",3,asOf)).toContain("not live");
 });
 it("does not emit infinite crosses or changes",()=>{
  expect(crossRate({period:curr.period,rates:{USD:1e-300,EUR:1e300}},"USD","EUR")).toBeNull();
  expect(crossChange({period:curr.period,rates:{EUR:1,USD:1e300}},{period:prev.period,rates:{EUR:1,USD:1e-300}},"EUR","USD")).toBeNull();
 });
 it("requires nonnegative integer contracts and distinguishes missing from zero",()=>{
  expect(contractCount(" ")).toBeNull();expect(contractCount(null)).toBeNull();expect(contractCount("0")).toBe(0);
  expect(positioning(1.5,2)).toBeNull();expect(positioning(true,2)).toBeNull();expect(positioning(-1,2)).toBeNull();
 });
 it("only compares complete coherent COT reports with valid counts",()=>{
  const newer=cot("2026-12-01"),older=cot("2026-11-24");
  expect(cotSnapshots([...newer,...older],asOf).map(x=>x.period)).toEqual(["2026-12-01","2026-11-24"]);
  expect(cotSnapshots([...newer,newer[0],...older],asOf).map(x=>x.period)).toEqual(["2026-11-24"]);
  expect(cotSnapshots([{...newer[0],asset_long:-1},...newer.slice(1)],asOf)).toEqual([]);
  expect(cotSnapshots([{...newer[0],open_interest:0},...newer.slice(1)],asOf)).toEqual([]);
  expect(cotSnapshots([{...newer[0],asset_long:1001},...newer.slice(1)],asOf)).toEqual([]);
 });
});
