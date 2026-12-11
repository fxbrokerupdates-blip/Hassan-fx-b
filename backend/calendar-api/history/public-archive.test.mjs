import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {appendArchive,collectArchive} from './public-archive.mjs';
const seed=JSON.parse(readFileSync(new URL('../../../pages/calendar-history.json',import.meta.url),'utf8'));
const now=new Date('2026-12-11T10:30:00Z'),metric='GDP, month on month',source='https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/november2026';
const e={provider:'ONS',currency:'GBP',date:'2026-12-11',utc:'2026-12-11T07:00:00Z',name:'GDP — November (month on month)',actual:{metric,value:'0.1%',source},previous:{metric,value:'0.0%',source},forecast:{metric,value:'5.0%',source:'https://example.com'},scheduleUnconfirmed:false};
const feed=(events)=>({schema:1,generatedAt:now.toISOString(),events,sourceHealth:{'ONS-GDP-Monthly':{status:'success',lastSuccess:now.toISOString()}}});
test('existing authorized snapshot preserved, new exact values appended, never forecast',()=>{
 const x=appendArchive(seed,feed([e]),now);assert.equal(x.added,2);assert.equal(x.archive.rows.length,277);assert.deepEqual(x.archive.rows.slice(0,275),seed.rows);
 assert.equal(x.archive.rows.at(-1).reference_period,'2026-11');assert.equal(x.archive.rows.at(-1).value_kind,'previous');
 assert.equal(appendArchive(x.archive,feed([e]),now).added,0);
});
test('reject wrong source, unknown identity, future, conflicting period, secondary and unhealthy source',()=>{
 const bad=[{...e,secondary:true},{...e,scheduleUnconfirmed:true},{...e,cancelled:true},{...e,currency:'USD'},{...e,utc:'2026-12-12T07:00:00Z'},{...e,actual:{...e.actual,source:'https://www.ons.gov.uk.evil.test/a'}},{...e,name:'GDP — May (month on month)'},{...e,actual:{...e.actual,metric:'Unknown measure'}}];
 assert.equal(appendArchive(seed,feed(bad),now).added,0);
 assert.equal(appendArchive(seed,{...feed([e]),sourceHealth:{}},now).added,0);
 assert.throws(()=>appendArchive(seed,{...feed([e]),generatedAt:'2026-12-10T00:00:00Z'},now));
});
test('source failure never prunes retained archive',()=>{const x=appendArchive(seed,feed([]),now);assert.equal(x.added,0);assert.equal(x.archive.rows.length,275);assert.equal(x.archive.asOf,seed.asOf);});

const unavailable=async()=>{throw Error('Source offline');};
const mirrorRow={provider:'BLS',currency:'USD',series_key:'us-cpi-mom',reference_period:'2026-11',release_stage:'initial',released_at:'2026-12-10T13:30:00Z',observed_at:'2026-12-11T10:00:00Z',value_kind:'actual',metric:'CPI-U all items, seasonally adjusted monthly change',value_text:'-0.1%',source_url:'https://www.bls.gov/news.release/archives/cpi_12102026.htm'};
test('main API outage does not prevent independent mirror archival',async()=>{
 const x=await collectArchive(seed,{official:unavailable,bls:async()=>[mirrorRow],boc:unavailable,now:()=>now});
 assert.equal(x.added,1);assert.equal(x.archive.rows.length,276);assert.deepEqual(x.archive.rows.slice(0,275),seed.rows);
 assert.deepEqual(x.health,{official:'unavailable',BLS:'success',BOC:'unavailable'});
});
test('malformed main response preserves independent mirror and total failure preserves seed',async()=>{
 const x=await collectArchive(seed,{official:async()=>({schema:99}),bls:async()=>[mirrorRow],boc:unavailable,now:()=>now});
 assert.equal(x.added,1);assert.equal(x.health.official,'rejected');
 await assert.rejects(collectArchive(seed,{official:unavailable,bls:unavailable,boc:unavailable,now:()=>now}),/All official archive sources/);
 assert.equal(seed.rows.length,275);
});
test('ABS exact original reference month and source cannot mismatch',()=>{
 const abs={provider:'Australian Bureau of Statistics',currency:'AUD',date:'2026-11-25',utc:'2026-11-25T00:30:00Z',name:'CPI — October (year on year)',actual:{metric:'Australian CPI, annual change',value:'4.9%',source:'https://www.abs.gov.au/statistics/economy/price-indexes-and-inflation/consumer-price-index-australia/oct-2026'}};
 const f=events=>({...feed(events),sourceHealth:{'ABS-CPI':{status:'success',lastSuccess:now.toISOString()}}});
 assert.equal(appendArchive(seed,f([abs]),now).added,1);
 assert.equal(appendArchive(seed,f([{...abs,actual:{...abs.actual,source:abs.actual.source.replace('oct-2026','sep-2026')}}]),now).added,0);
});
