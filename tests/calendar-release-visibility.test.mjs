import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const code=fs.readFileSync(new URL('../pages/calendar-api.js',import.meta.url),'utf8');
const marker='window.FXCalendar=Object.freeze({mount});';
assert.equal(code.split(marker).length,2);
const context={window:{}};
vm.runInNewContext(code.replace(marker,'window.FXCalendar={forecastRows,mergeForecast,range,forecastResponse,historyRows,retainedCalendarRows};'),context);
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

const historyData=JSON.parse(fs.readFileSync(new URL('../pages/calendar-history.json',import.meta.url),'utf8'));
const historyRows=context.window.FXCalendar.historyRows;
const historyNow=Date.parse('2026-12-12T00:00:00Z');
test('official archive snapshot: genuine fields, distinct release series, no forecast injection',()=>{
 assert.equal(historyData.rows.length,275);
 assert.equal(new Set(historyData.rows.map(r=>r.provider+'|'+r.series_key)).size,29);
 assert.equal(historyData.rows.filter(r=>r.value_kind==='actual').length,144);
 assert.ok(historyData.rows.every(r=>['actual','previous','revised_previous'].includes(r.value_kind)&&Date.parse(r.released_at)<historyNow));
 const gdp=historyRows(historyData,{provider:'ONS',currency:'GBP',name:'GDP — October (month on month)',actual:{metric:'GDP, month on month'}},historyNow);
 assert.equal(gdp.length,3);
 assert.equal(gdp.at(-1).actual.value,'0.0%');
 assert.equal(gdp.at(-1).previous.value,'0.2%');
 assert.ok(gdp.every(x=>x.metric==='GDP, month on month'&&!x.forecast));
 assert.equal(historyRows(historyData,{provider:'ONS',currency:'USD',actual:{metric:'GDP, month on month'}},historyNow).length,0);
 assert.equal(historyRows(historyData,{provider:'ONS',currency:'GBP',secondary:true,actual:{metric:'GDP, month on month'}},historyNow).length,0);
 assert.equal(historyRows(historyData,{provider:'ONS',currency:'GBP',name:'GDP release'},historyNow).length,0);
 const rate=historyRows(historyData,{provider:'Reserve Bank of Australia',currency:'AUD',name:'RBA monetary policy decision'},historyNow);
 assert.equal(rate.length,24);
 assert.ok(rate.every(x=>x.stage==='decision'));
});
test('history rejects mixed series and conflicting official values, never fills unknowns',()=>{
 const event={provider:'ONS',currency:'GBP',actual:{metric:'GDP, month on month'}};
 const row=historyData.rows.find(r=>r.series_key==='uk-gdp-mom'&&r.value_kind==='actual');
 const conflict={...row,value_text:'999%'};
 const rows=historyRows({...historyData,rows:[row,conflict]},event,historyNow);
 assert.equal(rows.length,0);
 assert.equal(historyRows({...historyData,rows:[row,{...row,series_key:'other-series'}]},event,historyNow).length,0);
 assert.equal(historyRows({...historyData,asOf:'2027-01-01'},event,historyNow).length,0);
});

test('old releases remain searchable without fabricating impact or historical forecasts',()=>{
 const retain=context.window.FXCalendar.retainedCalendarRows;
 const rows=retain(historyData,[],historyNow);
 assert.ok(rows.length>100);
 const rate=rows.find(r=>r.provider==='Reserve Bank of Australia'&&r.date==='2024-02-06');
 assert.ok(rate);assert.equal(rate.impact,'Unrated');assert.equal(rate.actual.value,'4.35%');assert.equal(rate.forecast,undefined);
 const live={provider:rate.provider,currency:rate.currency,utc:rate.utc,actual:{...rate.actual},name:'RBA monetary policy decision'};
 assert.equal(retain(historyData,[live],historyNow).length,rows.length);
 assert.equal(range(rows,'custom','UTC',new Date(historyNow),'2024-02-06','2024-02-06').length,1);
 assert.equal(retain(historyData,[],Date.parse('2026-12-12T00:00:00Z')).filter(r=>Date.parse(r.utc)>=Date.parse('2026-12-10T00:00:00Z')).length,0);
});
