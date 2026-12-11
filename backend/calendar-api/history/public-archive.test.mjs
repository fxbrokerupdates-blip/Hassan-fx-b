import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {appendArchive} from './public-archive.mjs';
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
