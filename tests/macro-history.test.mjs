import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source=fs.readFileSync(new URL('../pages/markets.js',import.meta.url),'utf8');
new vm.Script(source);
const start=source.indexOf('function macroValid(');
const end=source.indexOf('async function macroPage(',start);
assert.ok(start>=0&&end>start);
const context=vm.createContext({});
vm.runInContext(source.slice(start,end)+'\nthis.summary=macroSummary;this.history=macroHistory;',context);
const {summary,history}=context;
const row=(period,value)=>({period,value});
test('chronological previous observation retains unchanged values',()=>{
 const r=summary([row('2025-01-01',4),row('2024-01-01',4),row('2023-01-01',3)]);
 assert.equal(r.previous.period,'2024-01-01');
 assert.equal(r.changed.period,'2023-01-01');
});
test('null, invalid and zero handling',()=>{
 assert.equal(summary([row('2025-01-01',null)]).latest,null);
 const r=summary([row('2025-01-01',null),row('2024-01-01',0),row('2023-01-01','invalid')]);
 assert.equal(r.latest.value,0);assert.equal(r.previous,null);
});
test('paginated historical reads exceed old 400-row cap',async()=>{
 const data=Array.from({length:701},(_,i)=>row(new Date(Date.UTC(2025,0,1)-i*86400000).toISOString().slice(0,10),i));
 const requests=[];
 const result=await history(async(table,p)=>{assert.equal(table,'macro_observations');requests.push(p);return data.filter(r=>!p.period||r.period<p.period.slice(3)).slice(0,Number(p.limit));},{area:'eq.US',indicator:'eq.policy_rate'},()=>true);
 assert.equal(result.length,701);assert.equal(requests.length,3);assert.equal(new Set(result.map(r=>r.period)).size,701);
});
test('stale request discarded and nonadvancing cursor rejected',async()=>{
 let active=true;
 assert.equal(await history(async()=>{active=false;return [row('2025-01-01',1)]},{},()=>active),null);
 const repeated=Array.from({length:250},()=>row('2025-01-01',1));
 await assert.rejects(history(async()=>repeated,{},()=>true),/Invalid history cursor/);
});
