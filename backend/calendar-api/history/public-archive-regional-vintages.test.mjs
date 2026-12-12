import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {regionalVintageRows,regionalEvidence,appendRegionalVintages} from './public-archive-regional-vintages.mjs';
const clock=new Date('2026-12-12T04:00:00Z');
const seed=JSON.parse(await readFile(new URL('../../../pages/calendar-history.json',import.meta.url),'utf8'));
test('publisher-dated regional observations are exact and source-linked',()=>{
 const rows=regionalVintageRows(clock);
 assert.equal(rows.length,21);
 assert.equal(rows.filter(r=>r.value_kind==='actual').length,14);
 assert.equal(rows.filter(r=>r.value_kind==='previous').length,7);
 assert.deepEqual([...new Set(rows.map(r=>r.currency))].sort(),['CHF','JPY','NZD']);
 assert.equal(rows.find(r=>r.series_key==='nz-cpi-yoy'&&r.reference_period==='2026-Q3'&&r.value_kind==='actual').value_text,'3.7%');
 assert.equal(rows.find(r=>r.series_key==='jp-cpi-yoy'&&r.reference_period==='2026-10'&&r.value_kind==='previous').value_text,'2.1%');
 assert.equal(rows.find(r=>r.series_key==='ch-cpi-mom'&&r.reference_period==='2026-11'&&r.value_kind==='actual').value_text,'-0.3%');
 assert.equal(regionalEvidence.length,3);
 assert.ok(rows.every(r=>Date.parse(r.released_at)<+clock&&r.source_url.startsWith('https://')&&r.observed_at===clock.toISOString()));
 assert.throws(()=>regionalVintageRows(new Date('2026-07-01T00:00:00Z')),/Future publication/);
});
test('append is idempotent, does not overwrite retained rows or invent forecasts',()=>{
 const first=appendRegionalVintages(seed,clock);
 assert.equal(first.added,21);assert.deepEqual(first.archive.rows.slice(0,seed.rows.length),seed.rows);
 const second=appendRegionalVintages(first.archive,new Date(+clock+60000));assert.equal(second.added,0);assert.deepEqual(second.archive,first.archive);
 assert.ok(first.archive.rows.slice(seed.rows.length).every(r=>['actual','previous'].includes(r.value_kind)));
 const conflict=structuredClone(first.archive);conflict.rows[conflict.rows.length-1].value_text='999%';
 assert.throws(()=>appendRegionalVintages(conflict,clock),/Conflicting regional observation/);
});
