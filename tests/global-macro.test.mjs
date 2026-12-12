import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source=fs.readFileSync(new URL('../pages/markets.js',import.meta.url),'utf8');
new vm.Script(source);
const a=source.indexOf('function macroValid('),b=source.indexOf('async function globalMacroPanel(',a);
assert.ok(a>=0&&b>a);
const ctx=vm.createContext({});
vm.runInContext(source.slice(a,b)+'\nthis.compare=macroComparison;this.rows=macroGlobalRows;this.periodLabel=macroPeriodLabel;this.adjacent=macroAdjacent;this.rangeStart=macroRangeStart;',ctx);
const {compare,rows}=ctx;
const row=(area,period,value,unit='annual percent',frequency='annual',source_series='NY.GDP.MKTP.KD.ZG')=>({area,period,value,unit,frequency,source_series});
test('comparison aligns reference periods without inventing absent values',()=>{
 const r=compare([row('US','2024-01-01',0),row('CN','2024-01-01',5),row('US','2025-01-01',2)],['US','CN']);
 assert.equal(r.common.length,1);assert.equal(r.common[0].values[0],0);assert.equal(r.matrix[1].values[1],null);
});
test('reject mixed frequencies, units and duplicated reference periods',()=>{
 assert.throws(()=>compare([row('US','2024-01-01',1),row('CN','2024-01-01',2,'USD')],['US','CN']),/Incompatible/);
 assert.throws(()=>compare([row('US','2024-01-01',1),row('CN','2024-01-01',2,'annual percent','monthly')],['US','CN']),/Incompatible/);
 assert.throws(()=>compare([row('US','2024-01-01',1),row('US','2024-01-01',2)],['US']),/Duplicate/);
});
test('four-economy monthly history paginates beyond PostgREST default limits',async()=>{
 const data=Array.from({length:1186},(_,i)=>({i}));
 const result=await rows(async(table,p)=>{assert.equal(table,'rpc/macro_global_history');return data.slice(Number(p.offset),Number(p.offset)+Number(p.limit));},{},()=>true);
 assert.equal(result.length,1186);
});
test('stale comparison discarded',async()=>{
 let current=true;assert.equal(await rows(async()=>{current=false;return [];},{},()=>current),null);
});

test('daily ECB observations retain dates, gaps, units and source identity',()=>{
 const r=compare([row('XM','2026-12-09',1.2,'percentage points','daily','YC.B.TEST'),row('XM','2026-12-11',1.3,'percentage points','daily','YC.B.TEST')],['XM']);
 assert.equal(r.frequency,'daily');assert.equal(r.matrix.length,2);assert.equal(r.matrix[1].period,'2026-12-11');assert.equal(r.unit,'percentage points');
});
test('large daily archive paginates all stored observations',async()=>{
 const data=Array.from({length:10208},(_,i)=>({i}));
 const result=await rows(async(table,p)=>data.slice(Number(p.offset),Number(p.offset)+Number(p.limit)),{},()=>true);
 assert.equal(result.length,10208);
});

test('quarterly GDP retains quarter labels, units and contiguous quarter spacing',()=>{
 const r=compare([row('XM','2026-01-01',0.1,'quarter-on-quarter percent','quarterly','MNA.TEST'),row('XM','2026-07-01',0.4,'quarter-on-quarter percent','quarterly','MNA.TEST')],['XM']);
 assert.equal(r.frequency,'quarterly');
 assert.equal(ctx.periodLabel(r.matrix[1].period,r.frequency),'2026 Q3');
 assert.equal(ctx.adjacent('2026-01-01','2026-04-01','quarterly'),true);
 assert.equal(ctx.adjacent('2026-01-01','2026-07-01','quarterly'),false);
 assert.equal(ctx.rangeStart('2026-07-01','quarterly',1),'2025-10-01');
 assert.equal(ctx.periodLabel('2026-10-01','monthly'),'2026-10');
});
test('history handles a server page cap without skipping rows',async()=>{
 const data=Array.from({length:1186},(_,i)=>({i}));
 const result=await rows(async(table,p)=>data.slice(Number(p.offset),Number(p.offset)+250),{},()=>true);
 assert.deepEqual(Array.from(result,x=>x.i),data.map(x=>x.i));
});
