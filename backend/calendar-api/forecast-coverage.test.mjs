import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const source=readFileSync(new URL('../../pages/calendar-api.js',import.meta.url),'utf8');
const context={window:{},Intl,Date,URL,AbortSignal,TextEncoder};
vm.runInNewContext(source.replace('Object.freeze({mount})','Object.freeze({mount,forecastResponse,mergeForecast,coverage,range,releaseState,surprise,retainedCalendarRows,readDatabaseArchive,loadArchive,exportRows,calendarExport,canRemind,reminderKey,reminderMessages,observeActualTransitions})'),context);
const {forecastResponse,mergeForecast,coverage,range,releaseState,surprise,retainedCalendarRows,readDatabaseArchive,loadArchive}=context.window.FXCalendar;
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

test('numeric coverage separates speeches, holidays, unknown schedules, cancellations and missing results',()=>{
 const due={utc:'2026-12-10T11:30:00Z'};
 const rows=[event('CPI MoM','USD',{...due,actual:forecast('0.1%'),previous:forecast('0.2%')}),event('CPI YoY','USD',due),event('Core CPI MoM','USD',{forecast:forecast('0.2%')}),event('Fed Chair Speaks','USD',due),event('Bank Holiday','USD',due),event('Unclassified release','USD',due),event('CPI YoY','USD',{...due,cancelled:true}),event('CPI MoM','USD',{scheduleUnconfirmed:true}),event('Trade Balance','USD',{forecast:forecast('20B'),forecastConflict:true})];
 const c=coverage(rows,now);
 assert.equal(c.total,9);assert.equal(c.eligible,4);assert.equal(c.released,2);assert.equal(c.actual,1);assert.equal(c.upcoming,2);assert.equal(c.upcomingForecast,1);assert.equal(c.previous,1);
 assert.equal(c.excluded.not_applicable,2);assert.equal(c.excluded.unknown,1);assert.equal(c.excluded.cancelled,1);assert.equal(c.excluded.unconfirmed,1);assert.equal(c.reasons.actual.upcoming,2);assert.equal(c.reasons.actual.awaiting_result,1);assert.equal(c.reasons.forecast.conflicting_sources,1);
});
test('US CPI headline and core aliases never mix monthly and annual measures',()=>{
 const a=event('CPI — November (month on month)','USD',{reference:'2026-11'});
 const vendor=event('Consumer Price Index MoM','USD',{id:'us-cpi',period:'2026-11',secondary:true,forecast:forecast('0.2%')});
 assert.equal(mergeForecast([a],cache([vendor]),now).length,1);
 for(const name of ['Consumer Price Index YoY','Core Consumer Price Index MoM'])assert.equal(mergeForecast([a],cache([{...vendor,name}]),now).length,2);
 assert.equal(mergeForecast([a],cache([{...vendor,period:'2026-10'}]),now).length,2);
});
test('New York and London local dates handle daylight saving and midnight boundaries',()=>{
 const rows=['2026-03-08T04:59:00Z','2026-03-08T05:00:00Z','2026-03-09T03:59:00Z','2026-03-09T04:00:00Z'].map((utc,i)=>event('CPI MoM '+i,'USD',{utc,date:utc.slice(0,10)}));
 assert.equal(range(rows,'today','America/New_York',new Date('2026-03-08T20:00:00Z')).length,2);
 const uk=['2026-03-29T00:00:00Z','2026-03-29T22:59:00Z','2026-03-29T23:00:00Z'].map(utc=>event('UK CPI','GBP',{utc,date:utc.slice(0,10)}));
 assert.equal(range(uk,'today','Europe/London',new Date('2026-03-29T20:00:00Z')).length,2);
});

test('same-time consensus cannot attach to an incompatible original official reference period',()=>{
 const official=event('CPI YoY','USD',{reference:'2026-11'});
 const vendor=event('CPI YoY','USD',{id:'period-conflict',secondary:true,period:'2025-11',forecast:forecast('3.5%')});
 assert.equal(mergeForecast([official],cache([vendor]),now)[0].forecast,undefined);
 const exact={...vendor,period:'2026-11'};
 assert.equal(mergeForecast([official],cache([exact]),now)[0].forecast.value,'3.5%');
});

const archived={provider:'National Bureau of Statistics of China',currency:'CNY',series_key:'cn-cpi-yoy',reference_period:'2026-10',release_stage:'initial',released_at:'2026-11-09T01:30:00Z',value_kind:'actual',metric:'China CPI, year on year',value_text:'0.7%',source_url:'https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965795.html'};
const retainedSeed={rows:[archived]};
const livePast={provider:archived.provider,currency:'CNY',name:'CPI — October (year on year)',reference:'2026-10',date:'2026-11-09',utc:archived.released_at,impact:'High',previous:{value:'0.6%',metric:archived.metric,source:archived.source_url}};
test('restore archived actual to exact live identity without duplicates or mutating live rows',()=>{
 const r=retainedCalendarRows(retainedSeed,[livePast],now);
 assert.equal(r.length,1);assert.equal(r[0].actual.value,'0.7%');assert.equal(r[0].previous.value,'0.6%');assert.equal(livePast.actual,undefined);
});
test('never overwrite live official actual or merge incompatible period, cancelled release, or uncertain identity',()=>{
 const fresh={...livePast,actual:{...livePast.previous,value:'0.8%'}};
 assert.equal(retainedCalendarRows(retainedSeed,[fresh],now)[0].actual.value,'0.8%');
 for(const e of [{...livePast,reference:'2025-10'},{...livePast,cancelled:true},{...livePast,scheduleUnconfirmed:true},{...livePast,reference:undefined}]){
  const r=retainedCalendarRows(retainedSeed,[e],now);assert.equal(r.length,2);assert.equal(r[0].actual,undefined);assert.equal(r[1].actual.value,'0.7%');
 }
});
test('conflicting historical values never become a displayed actual',()=>{
 const d={rows:[archived,{...archived,value_text:'9.9%'}]};
 const r=retainedCalendarRows(d,[livePast],now);assert.equal(r.length,1);assert.equal(r[0].actual,undefined);
});

test('read-only isolated archive database validates provenance, cursor and complete bounded pages',async()=>{
 const source=JSON.parse(readFileSync(new URL('../../pages/calendar-history.json',import.meta.url),'utf8')).rows;
 // The dated seed includes December 11 releases; use a deterministic import clock after every seed release.
 const archiveNow=Date.parse('2026-12-11T13:30:00Z');
 const batch=source.slice(0,275).map((row,i)=>({...row,archive_id:i+1,observed_at:row.observed_at||new Date(archiveNow-1000).toISOString()}));
 assert.ok(batch.every(row=>Date.parse(row.released_at)<=Date.parse(row.observed_at)&&Date.parse(row.observed_at)<=archiveNow));
 const fake=rows=>async(url,opts)=>{assert.match(url,/fx_calendar_official_archive/);assert.equal(opts.credentials,'omit');assert.equal(opts.redirect,'error');return {ok:true,text:async()=>JSON.stringify(rows)}};
 const result=await readDatabaseArchive(fake(batch),archiveNow);
 assert.equal(result.source,'database');assert.equal(result.rows.length,275);assert.equal(result.rows[0].archive_id,undefined);
 await assert.rejects(()=>readDatabaseArchive(fake(batch.slice(0,274)),archiveNow),/Incomplete/);
 await assert.rejects(()=>readDatabaseArchive(fake([{...batch[0],source_url:'https://example.com/private'},...batch.slice(1)]),archiveNow),/Invalid archive observation/);
 await assert.rejects(()=>readDatabaseArchive(fake([{...batch[0],released_at:'2027-01-01T00:00:00Z'},...batch.slice(1)]),archiveNow),/Invalid archive observation/);
 await assert.rejects(()=>readDatabaseArchive(fake([batch[0],batch[0],...batch.slice(2)]),archiveNow),/Invalid archive observation/);
 await assert.rejects(()=>readDatabaseArchive(fake([{...batch[0],observed_at:new Date(Date.parse(batch[0].released_at)-1000).toISOString()},...batch.slice(1)]),archiveNow),/Invalid archive observation/);
 await assert.rejects(()=>readDatabaseArchive(fake([{...batch[0],observed_at:new Date(archiveNow+61000).toISOString()},...batch.slice(1)]),archiveNow),/Invalid archive observation/);
});


test('archive connection failure selects fallback and retries to recover automatically',async()=>{
 const rows=JSON.parse(readFileSync(new URL('../../pages/calendar-history.json',import.meta.url),'utf8')).rows;
 let clock=Date.parse('2026-12-11T14:00:00Z'),available=false,attempts=0;
 class Clock extends Date{static now(){return clock}}
 const dbRows=rows.slice(0,275).map((r,i)=>({...r,archive_id:i+1,observed_at:r.observed_at||new Date(clock-1000).toISOString()}));
 const snapshot={schema:1,mode:'dated-official-archive-snapshot',asOf:'2026-12-11',rows};
 const sandbox={window:{},Intl,Date:Clock,URL,AbortSignal,location:{hostname:'www.forexbrokerupdates.com'},document:{currentScript:{src:'https://www.forexbrokerupdates.com/pages/calendar-api.js'}},fetch:async(url)=>{
  if(url.includes('/rest/v1/')){attempts++;if(!available)throw Error('simulated connection failure');return {ok:true,text:async()=>JSON.stringify(dbRows)}}
  return {ok:true,json:async()=>snapshot,text:async()=>JSON.stringify(snapshot)};
 }};
 vm.runInNewContext(source.replace('Object.freeze({mount})','Object.freeze({mount,loadArchive})'),sandbox);
 const load=sandbox.window.FXCalendar.loadArchive;
 assert.equal((await load()).source,'github');
 clock+=59000;assert.equal((await load()).source,'github');assert.equal(attempts,1);
 available=true;clock+=2000;assert.equal((await load()).source,'database');assert.equal(attempts,2);
 available=false;clock+=15*60000+1;assert.equal((await load()).source,'github');
 available=true;clock+=61000;assert.equal((await load()).source,'database');assert.equal(attempts,4);
});

test('grouped official Actual and Previous values count; malformed groups and ranges do not become scalar surprises',()=>{
 const e=event('Nonfarm Payrolls','USD',{utc:'2026-12-10T11:30:00Z',actual:forecast('-6,000'),previous:forecast('+165,000'),forecast:forecast('90,000')});
 const m=coverage([e],now);assert.equal(m.actual,1);assert.equal(m.previous,1);assert.equal(surprise(e),'below');
 assert.equal(surprise({...e,actual:forecast('12,34')}),null);
 assert.equal(surprise({...e,actual:forecast('4.00–4.25%'),forecast:forecast('4.25%')}),null);
});
test('official Swiss policy and BLS unadjusted annual CPI match only precise authorized counterparts',()=>{
 const a=event('SNB monetary policy assessment','CHF',{provider:'Swiss National Bank',actual:forecast('0.0%')});
 const b=event('Policy Rate','CHF',{provider:'Narwhal',country:'CHE',id:'ch-rate',secondary:true,forecast:forecast('0%','https://narwhalapi.com/api/economic-calendar')});
 assert.equal(mergeForecast([a],cache([b]),now).length,1);
 assert.equal(mergeForecast([a],cache([{...b,country:'USA'}]),now).length,2);
 const c=event('CPI — November (year on year)','USD',{provider:'BLS',reference:'2026-11',actual:{...forecast('3.7%'),metric:'CPI-U all items, unadjusted annual change'}});
 const d=event('CPI YoY NSA','USD',{provider:'Narwhal',country:'USA',period:'2026-11',id:'cpi-nsa',secondary:true,forecast:b.forecast});
 assert.equal(mergeForecast([c],cache([d]),now).length,1);
 for(const patch of [{period:'2026-10'},{name:'Core CPI YoY NSA'},{country:'CAN'}])assert.equal(mergeForecast([c],cache([{...d,...patch}]),now).length,2);
});
test('ONS rolling GDP and output measures require same canonical period and country',()=>{
 for(const [series,name,label] of [['uk-gdp-3m3m','GDP — October (three months on three months)','GDP 3m 3m/3m'],['uk-industrial-production-mom','Industrial production — October (month on month)','Industrial Production MoM'],['uk-construction-output-mom','Construction output — October (month on month)','Construction Output MoM']]){
  const a=event(name,'GBP',{provider:'ONS',reference:'2026-10',series_key:series});
  const b=event(label,'GBP',{provider:'Narwhal',country:'GBR',id:series,period:'2026-10',secondary:true,forecast:forecast('0.3%','https://narwhalapi.com/api/economic-calendar')});
  assert.equal(mergeForecast([a],cache([b]),now).length,1);
  assert.equal(mergeForecast([a],cache([{...b,period:'2026-09'}]),now).length,2);
  assert.equal(mergeForecast([a],cache([{...b,country:'USA'}]),now).length,2);
 }
});

test('authorized exports include only attributed first-party ONS fields and no consensus or restricted rows',()=>{
 const {exportRows,calendarExport}=context.window.FXCalendar;
 const url='https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/october2026';
 const e=event('GDP, UK','GBP',{provider:'ONS',url,attribution:'ONS: Adapted from data from the Office for National Statistics licensed under the Open Government Licence v.3.0',actual:{value:'0.0%',source:url},forecast:{value:'0.1%',source:'https://narwhalapi.com/api/economic-calendar'},previous:{value:'0.2%',source:'https://showmytrades.com/tools/economic-calendar'}});
 const rows=[e,{...e,provider:'Narwhal'},{...e,secondary:true},{...e,attribution:undefined},{...e,url:'https://invalid.example/'},{...e,cancelled:true}];
 assert.equal(exportRows(rows).length,1);assert.equal(exportRows(rows)[0].actual,'0.0%');assert.equal(exportRows(rows)[0].previous,undefined);
 for(const format of ['csv','json','ics']){const payload=calendarExport(rows,format,now);assert.ok(!payload.includes('narwhalapi'));assert.ok(!payload.includes('showmytrades'));assert.ok(!payload.includes('invalid.example'));}
 assert.match(calendarExport(rows,'ics',now),/DTSTART:20261210T133000Z/);
 assert.ok(calendarExport([{...e,name:'=1+1'}],'csv',now).includes("\"'=1+1\""));
});
test('opt-in tab reminders fire only at the scheduled time and cancel on explicit schedule change',()=>{
 const {canRemind,reminderKey,reminderMessages}=context.window.FXCalendar;
 const e=event('GDP','GBP',{provider:'ONS'}),key=reminderKey(e),due=Date.parse(utc),make=()=>new Map([[key,{name:'GDP',due}]]);
 assert.equal(canRemind(e,now),true);assert.equal(canRemind({...e,secondary:true},now),false);assert.equal(canRemind({...e,scheduleUnconfirmed:true},now),false);
 assert.equal(reminderMessages(make(),[e],now).length,0);
 const reminders=make();assert.match(reminderMessages(reminders,[e],due)[0],/scheduled release time reached/);assert.equal(reminders.size,0);
 assert.match(reminderMessages(make(),[{...e,cancelled:true}],due)[0],/cancelled/);
 assert.match(reminderMessages(make(),[{...e,utc:'2026-12-10T14:30:00Z'}],due)[0],/cancelled/);
});

test('Fed target ranges count as official released observations but never scalar surprises',()=>{
 const e=event('FOMC policy meeting — final day','USD',{provider:'Federal Reserve',utc:'2026-12-09T19:00:00Z',actual:{value:'4.00–4.25%',metric:'Federal funds target range'},previous:{value:'3.75–4.00%',metric:'Federal funds target range'},forecast:forecast('4.25%')});
 const m=coverage([e],now);assert.equal(m.actual,1);assert.equal(m.previous,1);assert.equal(surprise(e),null);
 assert.equal(coverage([{...e,actual:{...e.actual,value:'5–4%'}}],now).actual,0);
});
test('observed publication latency is only recorded for newly visible official actual with exact evidence',()=>{
 const observe=context.window.FXCalendar.observeActualTransitions,source='https://www.federalreserve.gov/newsevents/pressreleases/monetary20261209a.htm';
 const before=event('Fed','USD',{provider:'Federal Reserve',utc:'2026-12-09T19:00:00Z'});
 const after={...before,publishedAt:before.utc,publicationTimeSource:source,actual:{value:'4%',source}};
 const api='2026-12-09T19:00:05Z',render='2026-12-09T19:00:06Z';
 assert.equal(observe([before],[after],api,render)[0].publicationToBrowserObservedMs,6000);
 assert.equal(observe([before],[after],api,render)[0].publicationToApiObservedMs,5000);
 assert.equal(observe([],[after],api,render).length,0);
 assert.equal(observe([after],[after],api,render).length,0);
 assert.equal(observe([before],[{...after,publicationTimeSource:'https://example.org'}],api,render).length,0);
 assert.equal(observe([before],[after],api,'2026-12-09T18:59:00Z').length,0);
});
