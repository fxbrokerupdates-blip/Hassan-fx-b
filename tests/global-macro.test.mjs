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

test('weekly claims retain actual Saturday dates and gaps',()=>{
 const r=compare([row('US','2026-11-07',215000,'claims','weekly','ETA539/InitialClaims/SA'),row('US','2026-11-14',218000,'claims','weekly','ETA539/InitialClaims/SA')],['US']);
 assert.equal(r.frequency,'weekly');assert.equal(ctx.periodLabel(r.matrix[1].period,'weekly'),'2026-11-14');
 assert.equal(ctx.adjacent('2026-11-07','2026-11-14','weekly'),true);
 assert.equal(ctx.adjacent('2026-11-07','2026-11-21','weekly'),false);
});
test('observed catalog snapshot reconciles selected series and separately retained daily policy observations',()=>{
 const d=JSON.parse(fs.readFileSync(new URL('./fixtures/global-macro-observed.json',import.meta.url),'utf8'));
 assert.equal(d.indicators.filter(x=>x.target).length,63);
 assert.equal(d.indicators.filter(x=>x.target&&Number(x.observations)>0).length,d.inventory.backed_targets);
 assert.equal(d.indicators.reduce((sum,x)=>sum+Number(x.observations),0),Number(d.inventory.catalog_observations));
 assert.equal(Number(d.inventory.catalog_observations)+Number(d.inventory.separate_daily_policy_observations)+Number(d.inventory.other_nonselected_observations||0),d.inventory.total);
 assert.equal(d.inventory.total,d.inventory.unique_keys);
 for(const k of ['deposit_rate','lending_facility_rate','bond_yield_2y','bond_yield_10y','gdp_deflator','cpi_mom','cpi_yoy','core_cpi_mom','core_cpi_yoy','ppi_mom','ppi_yoy','nonfarm_payrolls','average_hourly_earnings','employment_change','job_vacancies','initial_claims','continuing_claims']){
   assert.ok(Number(d.indicators.find(x=>x.key===k)?.observations)>0,k);
 }
});

test('Eurostat snapshot preserves region-scoped comparable series, quarterly housing definition and attribution',()=>{
 const d=JSON.parse(fs.readFileSync(new URL('./fixtures/global-macro-observed.json',import.meta.url),'utf8'));
 for(const k of ['industrial_production','manufacturing_production','retail_sales_mom','retail_sales_yoy','house_price_index']){
   const m=d.indicators.find(x=>x.key===k);
   assert.ok(Number(m.observations)>0&&Number(m.economies)>=4,k);
   assert.ok(m.source_organization.startsWith('Eurostat,'));
   assert.ok(d[k].length>0);
 }
 assert.equal(d.indicators.find(x=>x.key==='house_price_index').frequency,'quarterly');
 assert.equal(d.indicators.find(x=>x.key==='house_price_index').unit,'index 2015=100');
 const allowed=new Set(['XM','DE','FR','IT']);
 assert.ok(d.industrial_production.every(r=>allowed.has(r.area)));
});

test('completion catalog preserves unavailable PMI and exact source scopes',()=>{
 const d=JSON.parse(fs.readFileSync(new URL('./fixtures/global-macro-observed.json',import.meta.url),'utf8'));
 assert.deepEqual(d.indicators.filter(x=>x.target&&!Number(x.observations)).map(x=>x.key).sort(),['composite_pmi','manufacturing_pmi','services_pmi']);
 for(const key of ['private_credit_growth','bank_lending_growth'])assert.equal(d.indicators.find(x=>x.key===key).economies,9);
 assert.equal(d.indicators.find(x=>x.key==='inflation_expectations').economies,11);
 for(const key of ['housing_starts','fx_reserves','central_bank_balance_sheet'])assert.equal(d.indicators.find(x=>x.key===key).economies,1);
 assert.ok(d.housing_starts.every(r=>r.area==='AU'&&r.frequency==='quarterly'&&r.unit==='dwellings'));
 assert.ok(d.fx_reserves.every(r=>r.area==='CA'&&r.unit==='million USD'));
 assert.ok(d.pce_yoy.every(r=>r.area==='US'&&r.published_at));
 assert.ok(compare(d.bank_lending_growth,['US','GB','JP','AU']).common.length>=4);
 assert.ok(compare(d.inflation_expectations,['DE','FR','IT','ES']).common.length>=12);
});
