import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const load=p=>{const window={};vm.runInNewContext(fs.readFileSync(p,'utf8'),{window});return window};
const C=load('pages/calculators.js').FXCalculators,M=load('pages/markets.js').FXMarkets;
const cases=[
['pip',{lots:1,contract:100000,pip:.01,fx:1/150},1000/150],
['position-size',{balance:2000,risk:2,stop:40,contract:100000,pip:.0001,fx:1},.1],
['margin',{lots:.5,contract:100000,price:1.2,fx:.8,leverage:50},960],
['profit',{entry:1.2,exit:1.19,side:-1,lots:.1,contract:100000,fx:.8,fees:2},78],
['risk-reward',{stop:20,target:50},2.5],
['compounding',{balance:1000,rate:10,periods:2},1210],
['ib-commission',{volume:12,rate:4},48],
['cashback',{volume:8,rate:2.5},20],
['swap',{lots:.5,rate:-3,nights:3},-4.5],
['spread',{lots:.5,contract:100000,pip:.0001,fx:1,spread:1.4},7],
['drawdown',{peak:2000,current:1500},25],
['fibonacci',{start:100,end:200},176.4],
['pivot',{high:120,low:90,close:105},105],
['currency-converter',{amount:100,rate:4.5},450],
['leverage',{notional:20000,equity:1000},20],
['trading-cost',{lots:2,contract:100000,pip:.0001,fx:1,spread:1,commission:7,other:2},36],
['break-even',{entry:1.2,side:-1,lots:1,contract:100000,fx:1,fees:10},1.1999],
['recovery',{loss:50},100],
['partial-close',{lots:2,percent:25,entry:100,exit:105,side:1,contract:100,fx:1},.5],
['portfolio-risk',{balance:1000,r1:20,r2:10,r3:5},3.5],
['position-management',{entry:1.1,side:1,lots:.1,contract:100000,pip:.0001,fx:1,stop:30,target:60},1.097]];
for(const [slug,v,expected] of cases)test('formula '+slug,()=>assert.ok(Math.abs(C.calculate(slug,v)[0][1]-expected)<1e-8));
test('all existing calculator fields reject missing, boolean, array and nonfinite values',()=>{for(const t of C.list){const raw=Object.fromEntries(t[2].split(' ').map(k=>[k,C.inputs[k][1]]));for(const k of Object.keys(raw))for(const invalid of [null,'',true,[],Infinity,'NaN'])assert.throws(()=>C.calculate(t[0],{...raw,[k]:invalid}),/Invalid/);}});
test('invalid direction, negative stop/FX, zero rate, bad ranges and impossible prices',()=>{for(const [slug,vals] of [['profit',{side:0}],['margin',{leverage:0}],['currency-converter',{rate:0}],['position-size',{stop:0}],['pip',{fx:-1}],['pivot',{low:2,high:1}],['compounding',{periods:1.5}],['break-even',{lots:0}],['position-management',{entry:.01,stop:1000}],['profit',{entry:0}]]){let t=C.list.find(x=>x[0]===slug),raw=Object.fromEntries(t[2].split(' ').map(k=>[k,C.inputs[k][1]]));assert.throws(()=>C.calculate(slug,{...raw,...vals}));}});
test('complete unique market instrument registry and corrected quote currency',()=>{assert.equal(M.allInstruments.length,24);assert.equal(new Set(M.allInstruments.map(x=>x[0])).size,24);assert.equal(M.allInstruments.find(x=>x[0]==='bnbusd')[2],'BINANCEUS:BNBUSD');});
test('reference alignment rejects invalid/future dates and conflicting duplicates',()=>{const dates=['2026-12-01','2026-12-02','2026-12-03','2026-12-04'];const rows=dates.flatMap((period,i)=>['USD','GBP','JPY','AUD','NZD','CAD','CHF'].map((currency,k)=>({period,currency,units_per_eur:1+k+i*.01})));rows.push({period:dates[3],currency:'USD',units_per_eur:9});rows.push(...['2099-01-01','2026-11-31'].flatMap(period=>['USD','GBP','JPY','AUD','NZD','CAD','CHF'].map(currency=>({period,currency,units_per_eur:1}))));let r=M.fxStats(rows,2);assert.equal(r.start,dates[0]);assert.equal(r.end,dates[2]);assert.ok(Math.abs(r.strength.reduce((a,b)=>a+b.value,0))<1e-8);assert.equal(M.fxStats(rows,1),null);assert.equal(M.fxStats(rows,2.5),null);});
