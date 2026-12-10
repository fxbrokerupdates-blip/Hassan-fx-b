import {test} from 'node:test';
import assert from 'node:assert/strict';
import {summarize,auditBiquote} from './biquote-forecast-audit.mjs';
const now=Date.parse('2026-12-10T15:00:00Z');
const row={id:'a:1',name:'CPI',countryCode:'US',currency:'USD',importance:'high',type:'indicator',time:'2026-12-11T13:30:00Z',timeMode:'exact',forecast:0,previous:0.3};
test('zero forecast valid, missing forecast and previous stay distinct; duplicate ID counted once',()=>{const r=summarize([row,row,{...row,id:'a:2',forecast:null}],now-86400000,now+7*86400000,now);assert.equal(r.length,2);assert.equal(r.filter(e=>e.forecast).length,1);});
test('wrong currency and date and holidays rejected',()=>{assert.equal(summarize([{...row,currency:'GBP'},{...row,type:'holiday'},{...row,time:'2025-12-11T13:30:00Z'}],now-86400000,now+7*86400000,now).length,0)});
test('bounded probe stops when network fails twice',async()=>{let calls=0;const r=await auditBiquote(async()=>{calls++;throw Error('network')},now);assert.equal(calls,2);assert.equal(r.totalForecasts,0);});
