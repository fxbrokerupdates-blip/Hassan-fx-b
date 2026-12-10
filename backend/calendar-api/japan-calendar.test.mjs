import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseJapanLabour,mergeJapanSchedule} from './japan-calendar.mjs';
const header='<table><tr><th colspan="2">Basic tabulation</th><th>Detailed tabulation</th></tr><tr><th>Reference month</th><th>Date of release</th><th>Reference month</th></tr>';
const row=(ref,date)=>'<tr><td>'+ref+'</td><td>'+date+'</td><td>unrelated</td></tr>';
const html=header+row('2026 October','December 1, 2026')+row('November','December 25')+row('December','January 29, 2027')+row('2027 January','March 2')+'</table>';
test('explicit year transitions and dates, no fabricated time/results',()=>{const rs=parseJapanLabour(html);assert.deepEqual(rs.map(r=>r.date),['2026-12-01','2026-12-25','2027-01-29','2027-03-02']);assert.ok(rs.every(r=>r.utc===null&&r.currency==='JPY'&&!r.actual&&r.attribution.includes('Statistics Bureau of Japan')));});
test('unknown or impossible date and year fail closed',()=>{assert.throws(()=>parseJapanLabour(html.replace('December 1, 2026','December 1')));assert.throws(()=>parseJapanLabour(html.replace('January 29, 2027','February 30, 2027')));assert.throws(()=>parseJapanLabour('<html>missing</html>'));});
test('exact duplicate suppression retains evidence',()=>{const rs=parseJapanLabour(html);const existing={...rs[0],actual:{value:'fixture'}};const out=mergeJapanSchedule([existing],rs);assert.equal(out.length,4);assert.equal(out[0].actual.value,'fixture');});
