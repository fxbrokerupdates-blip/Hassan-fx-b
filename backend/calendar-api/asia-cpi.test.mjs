import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseAbsCpi,mergeRegionalCpi} from './asia-cpi.mjs';
const now=new Date('2026-12-11T11:00:00Z');
const fixture='<h1>Consumer Price Index, Australia, October 2026</h1><p>Released 25/11/2026</p><time datetime="2026-11-25T00:30:00Z"></time><p>CPI annual inflation was 4.9 per cent in the 12 months to October 2026, up from 4.3 per cent in the 12 months to September 2026. Trimmed mean annual inflation was 3.8 per cent in the 12 months to October 2026, up from 3.6 per cent in the 12 months to September 2026.</p><p>In the month of October, the CPI rose 0.5% in original and 0.7% in seasonally adjusted terms.</p>';
test('exact release timestamp, four distinct measures, previous values and deduplication',()=>{
 const rows=parseAbsCpi(fixture,now);assert.equal(rows.length,4);
 assert.deepEqual(rows.map(r=>r.actual.value),['4.9%','3.8%','0.5%','0.7%']);assert.deepEqual(rows.map(r=>r.previous?.value),['4.3%','3.6%',undefined,undefined]);
 assert.equal(new Set(rows.map(r=>r.actual.metric)).size,4);
 assert.equal(mergeRegionalCpi(rows,rows).length,4);
 assert.equal(mergeRegionalCpi([{...rows[0],cancelled:true}],rows).filter(r=>r.name===rows[0].name)[0].cancelled,true);
});
test('reject unsupported release times and future publication',()=>{
 assert.throws(()=>parseAbsCpi(fixture.replace('00:30:00Z','01:30:00Z'),now));
 assert.throws(()=>parseAbsCpi(fixture,new Date('2026-11-24')));
 assert.throws(()=>parseAbsCpi(fixture.replace('25/11/2026','24/11/2026'),now));
});
