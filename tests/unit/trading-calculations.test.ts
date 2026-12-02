import {describe,it,expect} from "vitest";import {calculateTrade,initial,floorLots} from "@/lib/trading/calculations";
const calc=(patch:Partial<typeof initial>={},side:"buy"|"sell"="buy")=>calculateTrade({...initial,...patch},side);
describe("linear trading calculations",()=>{
 it("EURUSD $1000 1% risk 50 pips",()=>{const x=calc();expect(x.riskCash).toBe(10);expect(x.perLot).toBeCloseTo(500);expect(x.size).toBeCloseTo(.02);expect(x.distance! / x.pip!).toBeCloseTo(50);expect(x.pipValue).toBeCloseTo(.2);expect(x.margin).toBeCloseTo(22);expect(x.pnl).toBeCloseTo(20);expect(x.stopCash).toBeCloseTo(10);});
 it("GBPUSD short, $30 budget",()=>{const x=calc({balance:"2000",risk:"1.5",entry:"1.25",stop:"1.255",target:"1.24",lots:".06"},"sell");expect(x.size).toBeCloseTo(.06);expect(x.pnl).toBeCloseTo(60);expect(x.stopCash).toBeCloseTo(30);});
 it("JPY quote conversion",()=>{const x=calc({entry:"150",stop:"149",target:"152",pip:".01",conversion:String(1/150),lots:".01"});expect(x.size).toBeCloseTo(.01);expect(x.pipValue).toBeCloseTo(.0666667);expect(x.margin).toBeCloseTo(10);});
 it("gold 100 oz and .1 pip",()=>{const x=calc({entry:"2000",stop:"1997",target:"2006",contract:"100",pip:".1",lots:".03"});expect(x.size).toBeCloseTo(.03);expect(x.pnl).toBeCloseTo(18);expect(x.stopCash).toBeCloseTo(9);expect(x.margin).toBeCloseTo(60);});
 it("rounds down and preserves tiny lot increments",()=>{expect(calc({balance:"999"}).size).toBeCloseTo(.01);expect(calc({balance:"1"}).size).toBe(0);expect(floorLots(1e-14,1e-12)).toBe(0);expect(floorLots(1,1e-20)).toBeNull();});
 it("invalid input",()=>{expect(calc({stop:"1.12"}).size).toBeNull();expect(calc({risk:"101"}).riskCash).toBeNull();expect(calc({conversion:""}).size).toBeNull();expect(calc({target:"1.09"}).pnl).toBeNull();});
});
it("does not round an exact decimal budget up or down at a lot boundary",()=>{expect(calc().size).toBe(.02);expect(calc({balance:"999.999999999999"}).size).toBe(.01);expect(calc({balance:"1000.000000000001"}).size).toBe(.02);});
