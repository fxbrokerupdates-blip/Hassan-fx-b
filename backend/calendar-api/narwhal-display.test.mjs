import {test} from 'node:test';
import assert from 'node:assert/strict';
import {displayRows,acquire,source} from './narwhal-display.mjs';
const now=Date.parse('2026-12-10T16:00:00Z');
const r={release_id:'00000000-0000-4000-8000-000000000001',country:'USA',name:'Inflation',at:'2026-12-11T13:30:00Z',date_basis:'official',period:'2026-11',importance:'high',status:'scheduled',values:[{measure:'cpi_yoy',unit:'percent',transformation:'year_over_year',consensus:'0'},{measure:'cpi_mom',unit:'percent',transformation:'month_over_month',previous:'0.3'}]};
test('forecast zero preserved, missing consensus never filled from previous',()=>{const rows=displayRows([r],now);assert.equal(rows.length,1);assert.equal(rows[0].forecast.value,'0%');assert.equal(rows[0].forecast.source,source);assert.equal(rows[0].name,'CPI YoY');assert.equal(rows[0].actual,undefined);});
test('skip separately marked terms, indicative dates, and duplicate values',()=>{assert.equal(displayRows([{...r,notice:'restricted'},{...r,date_basis:'indicative'},{...r,values:[r.values[0],r.values[0]]}],now).length,0);});
test('preserve distinct reference periods and currency units',()=>{const rows=displayRows([{...r,values:[{...r.values[0],period:'2026-10'},r.values[0],{measure:'trade_balance',unit:'currency',currency:'USD',scale:'billions',consensus:'-1.5'}]}],now);assert.equal(rows.length,3);assert.equal(rows[2].forecast.value,'-1.5 USD billions');assert.notEqual(rows[0].id,rows[1].id);});
test('authenticated bounded query, no calls without key and no paid fallback',async()=>{assert.equal((await acquire({key:'',now})).calls,0);let n=0;const p=await acquire({key:'fixture',now,fetcher:async(u,o)=>{assert.equal(o.headers.Authorization,'Bearer fixture');assert.equal(u.hostname,'api.narwhalapi.com');n++;return {ok:false,status:402}}});assert.equal(n,1);assert.equal(p.rows.length,0);assert.equal(p.status,'http_402');});

import forecastHandler,{createForecastCache,publicForecastSnapshot} from './api/calendar/forecasts.mjs';
test('bare request tolerates platform routing metadata; caller query cannot override fixed acquisition',async()=>{const saved=process.env.NARWHAL_API_KEY;delete process.env.NARWHAL_API_KEY;const response=()=>({headers:{},setHeader(k,v){this.headers[k]=v},status(n){this.code=n;return this},json(b){this.body=b;return this}});try{let res=response();await forecastHandler({method:'GET',url:'/api/calendar/forecasts',query:{__vercel_route:'forecasts'},headers:{}},res);assert.equal(res.code,200);assert.equal(res.body.status,'unavailable');assert.equal('diagnostics' in res.body,false);assert.equal('refreshStatus' in res.body,false);res=response();await forecastHandler({method:'GET',url:'/api/calendar/forecasts?start_date=2020-01-01',query:{start_date:'2020-01-01'},headers:{}},res);assert.equal(res.code,200);assert.equal(res.body.status,'unavailable');assert.equal('diagnostics' in res.body,false);assert.equal('refreshStatus' in res.body,false);}finally{if(saved!==undefined)process.env.NARWHAL_API_KEY=saved;}});

test('concurrent refreshes share one provider acquisition and hourly budget',async()=>{
 let t=now,calls=0;
 const read=createForecastCache({clock:()=>t,key:()=> 'fixture',loader:async()=>{calls++;return {status:'success',rows:[{id:'test'}]};}});
 const snapshots=await Promise.all(Array.from({length:20},()=>read()));
 assert.equal(calls,1);assert.ok(snapshots.every(x=>x.generatedAt===snapshots[0].generatedAt));
 t+=3599999;await read();assert.equal(calls,1);
 t+=1;await read();assert.equal(calls,2);
});
test('quota failure retains original timestamp for no more than the existing freshness window',async()=>{
 let t=now,calls=0;
 const read=createForecastCache({clock:()=>t,key:()=> 'fixture',loader:async()=>{calls++;return calls===1?{status:'success',rows:[{id:'test'}]}:{status:'http_429',rows:[]};}});
 const first=await read();
 t+=3600000;
 const retained=await read();assert.equal(retained.retained,true);assert.equal(retained.refreshStatus,'http_429');assert.equal(retained.generatedAt,first.generatedAt);assert.equal(retained.events.length,1);
 t+=60001;const expired=await read();assert.equal(expired.status,'http_429');assert.equal(expired.events.length,0);assert.equal(calls,2);
 t=now+7200000;await read();assert.equal(calls,3);
});
test('cross-page conflicts are withheld, identical values deduplicated, currencies counted',async()=>{
 let calls=0;const row={...r,values:[r.values[0]]};
 const result=await acquire({key:'fixture',now,fetcher:async()=>{calls++;return {ok:true,text:async()=>JSON.stringify(calls===1?{releases:[row],next_cursor:'next'}:{releases:[{...row,values:[{...r.values[0],consensus:'1'}]},{...row,country:'AUS',release_id:'00000000-0000-4000-8000-000000000002'}]})};}});
 assert.equal(calls,2);assert.equal(result.rows.length,1);assert.equal(result.rows[0].currency,'AUD');assert.equal(result.diagnostics.byCurrency.AUD,1);assert.equal(result.diagnostics.byCurrency.USD,0);assert.equal(result.diagnostics.conflictingMeasures,1);assert.equal(result.diagnostics.pageLimitReached,false);
});
test('four-page cap remains unchanged with explicit coverage diagnostics',async()=>{
 let calls=0;const result=await acquire({key:'fixture',now,fetcher:async()=>{calls++;return {ok:true,text:async()=>JSON.stringify({releases:[r],next_cursor:'cursor-'+calls})};}});
 assert.equal(calls,4);assert.equal(result.status,'partial');assert.equal(result.rows.length,1);assert.equal(result.diagnostics.pageLimitReached,true);assert.equal(result.diagnostics.byCurrency.USD,1);
});

test('public forecast envelope excludes operational diagnostics and preserves valid data and freshness',()=>{
 const events=[{id:'fixture'}],generatedAt='2026-12-12T00:00:00Z';
 assert.deepEqual(publicForecastSnapshot({schema:1,status:'partial',generatedAt,events,retained:true,diagnostics:{calls:4},refreshStatus:'http_429'}),{schema:1,status:'partial',generatedAt,events,retained:true});
 assert.deepEqual(publicForecastSnapshot({status:'missing_credentials',generatedAt,events,diagnostics:{secret:'fixture'}}),{schema:1,status:'unavailable',generatedAt,events:[]});
});

test('public forecast rows exclude unrecognized and nested operational fields',()=>{
 const event={id:'fixture',currency:'USD',name:'Test',provider:'Narwhal',secret:'fixture-only',diagnostics:{internal:true},forecast:{value:'2.4%',source:'https://example.test',internal:'fixture-only'}};
 const output=publicForecastSnapshot({status:'success',generatedAt:'2026-12-12T00:00:00Z',events:[event]});
 assert.deepEqual(output.events,[{id:'fixture',currency:'USD',name:'Test',provider:'Narwhal',forecast:{value:'2.4%',source:'https://example.test'}}]);
 assert.equal(event.forecast.internal,'fixture-only');
});
