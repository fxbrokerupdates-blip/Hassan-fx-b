import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const source=readFileSync(new URL('../../pages/calendar-api.js',import.meta.url),'utf8');
const context={window:{},Intl,Date,URL};
vm.runInNewContext(source.replace('Object.freeze({mount,reset})','Object.freeze({mount,reset,forecastResponse,mergeForecast,coverage,range,releaseState,surprise})'),context);
const {forecastResponse,mergeForecast,coverage,range,releaseState,surprise}=context.window.FXCalendar;
const now=Date.parse('2026-12-10T12:00:00Z'),utc='2026-12-10T13:30:00Z';
const event=(name,currency='USD',extra={})=>({name,currency,utc,date:utc.slice(0,10),impact:'High',provider:'Official',...extra});
const cache=(rows,success=now)=>({rows,success,status:'available'});
const forecast=(value,source='https://showmytrades.com/tools/economic-calendar')=>({value,source});
test('aliases merge same exact time, preserve official result, never copy previous to forecast',()=>{
 const a=event('Employment situation — November (NFP)','USD',{actual:forecast('100K','https://www.bls.gov/'),previous:forecast('90K')});
 const b=event('Nonfarm Payrolls','USD',{id:'x',secondary:true,forecast:forecast('85K'),actual:forecast('99K')});
 const m=mergeForecast([a],cache([b]),now);
 assert.equal(m.length,1);assert.equal(m[0].forecast.value,'85K');assert.equal(m[0].actual.value,'100K');
 assert.equal(mergeForecast([a],cache([{...b,forecast:undefined}]),now)[0].forecast,undefined);
});
test('wrong currency, timestamp, units or series never merged',()=>{
 const a=event('CPI YoY');
 for(const b of [event('CPI MoM','USD',{id:'x',secondary:true,forecast:forecast('1%')}),event('CPI YoY','CAD',{id:'x',secondary:true,forecast:forecast('1%')}),event('CPI YoY','USD',{id:'x',secondary:true,utc:'2026-12-10T14:30:00Z',forecast:forecast('1%')})]){
  const m=mergeForecast([a],cache([b]),now);assert.equal(m.length,2);assert.equal(m[0].forecast,undefined);
 }
});
test('source priority, conflict detection, missing forecast failover and stale source exclusion',()=>{
 const a=event('Nonfarm Payrolls');
 const b=event('Nonfarm Payrolls','USD',{id:'x',secondary:true,forecast:forecast('85K')});
 const c=event('Non Farm Payrolls','USD',{id:'y',secondary:true,provider:'Other',forecast:forecast('95K','https://example.org/')});
 let m=mergeForecast([a],[cache([b]),cache([c])],now);
 assert.equal(m.length,1);assert.equal(m[0].forecast.value,'85K');assert.equal(m[0].forecastConflict,true);
 m=mergeForecast([a],[cache([b],now-31*60000),cache([c])],now);assert.equal(m[0].forecast.value,'95K');
});
test('coverage counts exclude cancelled and uncertain actuals; last week is correct',()=>{
 const past=event('Past','USD',{utc:'2026-12-03T12:00:00Z',date:'2026-12-03',actual:forecast('1%')});
 const next=event('Upcoming','USD',{forecast:forecast('2%')});
 const c=coverage([past,next,{...past,cancelled:true}],now);
 assert.equal(c.released,1);assert.equal(c.actual,1);assert.equal(c.upcomingForecast,1);assert.equal(range([past,next],'last-week','Asia/Kuala_Lumpur',new Date(now)).length,1);
});

test('UK CPI and US PCE exact-basis semantic matching preserves separate measures and periods',()=>{
 const a=event('CPI — October (year on year)','GBP');
 const vendor=event('Consumer Price Index YoY','GBP',{id:'cpi',secondary:true,forecast:forecast('3.5%')});
 assert.equal(mergeForecast([a],cache([vendor]),now).length,1);
 assert.equal(mergeForecast([a],cache([vendor]),now)[0].forecast.value,'3.5%');
 assert.equal(mergeForecast([a],cache([{...vendor,name:'Consumer Price Index MoM'}]),now).length,2);
 assert.equal(mergeForecast([a],cache([{...vendor,name:'CPI — September (year on year)'}]),now).length,2);
 const p=event('Core PCE price index — October (month on month)');
 const q=event('Core PCE Price Index MoM','USD',{id:'pce',secondary:true,forecast:forecast('0.2%')});
 assert.equal(mergeForecast([p],cache([q]),now).length,1);
 assert.equal(mergeForecast([p],cache([{...q,name:'PCE Price Index MoM'}]),now).length,2);
});

test('recover consensus from a single-source schedule confirmed by exact official time and identity',()=>{const a=event('Nonfarm Payrolls','USD',{reference:'2026-11'});const b=event('Nonfarm Payrolls','USD',{id:'single',secondary:true,period:'2026-11',scheduleUnconfirmed:true,confidence:'single_source',providerStatus:'scheduled',forecast:forecast('85K'),previous:forecast('90K'),actual:forecast('99K')});const m=mergeForecast([a],cache([b]),now);assert.equal(m.length,1);assert.equal(m[0].forecast.value,'85K');assert.equal(m[0].previous,undefined);assert.equal(m[0].actual,undefined);for(const patch of [{confidence:'sources_disagree'},{providerStatus:'tentative'}])assert.equal(mergeForecast([a],cache([{...b,...patch}]),now)[0].forecast,undefined);assert.equal(mergeForecast([{...a,scheduleUnconfirmed:true}],cache([b]),now)[0].forecast,undefined);assert.equal(mergeForecast([a],cache([{...b,period:'2026-10'}]),now)[0].forecast,undefined);});

test('forward excludes earlier local dates and rolls over across year/week boundaries',()=>{const dates=['2026-12-30T15:59:00Z','2026-12-30T16:00:00Z','2026-12-31T16:00:00Z','2027-01-03T16:00:00Z'].map((utc,i)=>event('event '+i,'USD',{utc,date:utc.slice(0,10)}));const tz='Asia/Kuala_Lumpur';assert.equal(range(dates,'forward',tz,new Date('2026-12-31T15:59:59Z')).length,3);assert.equal(range(dates,'forward',tz,new Date('2026-12-31T16:00:00Z')).length,2);assert.equal(range(dates,'today',tz,new Date('2026-12-31T16:00:00Z')).length,1);assert.equal(range(dates,'next-week',tz,new Date('2026-12-31T16:00:00Z')).length,1);assert.equal(range(dates,'yesterday',tz,new Date('2026-12-31T16:00:00Z')).length,1);});
test('release lifecycle and numerical surprises do not imply currency direction',()=>{const e=event('CPI YoY');assert.equal(releaseState(e,now),'Upcoming');assert.equal(releaseState(e,Date.parse(utc)),'Awaiting result');assert.equal(releaseState({...e,actual:forecast('2.1%')},Date.parse(utc)),'Released');assert.equal(releaseState({...e,cancelled:true},now),'Cancelled');assert.equal(surprise({...e,actual:forecast('2.1%'),forecast:forecast('2.0%')}),'above');assert.equal(surprise({...e,actual:forecast('2K'),forecast:forecast('2%')}),null);assert.equal(surprise({...e,actual:forecast('2%'),forecast:forecast('1%'),forecastConflict:true}),null);});
