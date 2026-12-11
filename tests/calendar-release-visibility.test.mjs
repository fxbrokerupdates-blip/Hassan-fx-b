import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const code=fs.readFileSync(new URL('../pages/calendar-api.js',import.meta.url),'utf8');
const marker='window.FXCalendar=Object.freeze({mount,reset});';
assert.equal(code.split(marker).length,2);
const context={window:{}};
vm.runInNewContext(code.replace(marker,'window.FXCalendar={forecastRows,mergeForecast,range,forecastResponse};'),context);
const {forecastRows,mergeForecast,range,forecastResponse}=context.window.FXCalendar;
const now=Date.parse('2026-12-10T07:00:00Z');
const event=(id,offset,confidence='official',status='scheduled')=>{const t=now+offset*3600000;return {id,title:'CPI',currency:'USD',ts:t/1000,time:new Date(t).toISOString(),impact:'high',status,confidence,actual:'2.5%',forecast:'2.4%',previous:'2.3%'}};
test('returned yesterday release survives parsing and merging',()=>{
 const rows=forecastRows({events:[event('yesterday',-25),event('old',-49),event('future',2)]},now);
 assert.equal(rows.length,2);
 const merged=mergeForecast([],{success:now,rows},now);
 assert.equal(merged.length,2);
 const yesterday=range(merged,'yesterday','Asia/Kuala_Lumpur',new Date(now));
 assert.equal(yesterday.length,1);
 assert.equal(yesterday[0].actual.value,'2.5%');
 assert.equal(merged.find(x=>x.id==='future').actual,undefined);
});
test('tentative actual is suppressed and stale responses are excluded',()=>{
 const rows=forecastRows({events:[event('tentative',-2,'official','tentative')]},now);
 assert.equal(rows[0].actual,undefined);
 assert.equal(mergeForecast([],{success:now-1800001,rows},now).length,0);
});
test('official values have priority over exact secondary match',()=>{
 const rows=forecastRows({events:[event('released',-2)]},now);
 const official={...rows[0],id:'official',secondary:false,actual:{value:'2.6%',source:'https://example.org'}};
 const merged=mergeForecast([official],{success:now,rows},now);
 assert.equal(merged.length,1);
 assert.equal(merged[0].actual.value,'2.6%');
});

test('fresh provider response is accepted and stale or invalid payload is rejected',()=>{
 const body={generated_at:new Date(now-600000).toISOString(),server_time:now/1000,events:[event('fresh',2)]};
 const result=forecastResponse(body,now);
 assert.equal(result.rows.length,1);
 assert.equal(result.generated,now-600000);
 assert.throws(()=>forecastResponse({...body,generated_at:new Date(now-1800001).toISOString()},now));
 assert.throws(()=>forecastResponse({...body,server_time:now/1000-3600},now));
 assert.throws(()=>forecastResponse({...body,generated_at:new Date(now+120000).toISOString()},now));
 assert.throws(()=>forecastResponse({...body,generated_at:undefined},now));
});
test('forecast timestamp is retained only for a real value and plausible update time',()=>{
 const update=new Date(now-3600000).toISOString();
 const rows=forecastRows({events:[{...event('valid',2),forecast_updated_at:update},{...event('future-time',3),forecast_updated_at:new Date(now+7200000).toISOString()},{...event('missing',4),forecast:'',forecast_updated_at:update}]},now);
 assert.equal(rows[0].forecast.updatedAt,update);
 assert.equal(rows[1].forecast.updatedAt,undefined);
 assert.equal(rows[2].forecast,undefined);
});
