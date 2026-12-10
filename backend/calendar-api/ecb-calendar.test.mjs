import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseEcbSchedule,mergeEcbSchedule,ECB_CALENDAR} from './ecb-calendar.mjs';
const row=(date,body)=>'<dt>'+date+'</dt><dd>Governing Council of the ECB: '+body+'</dd>';
const meeting='monetary policy meeting in Frankfurt (Day 2), followed by press conference';
test('official meeting dates only; ignores day 1 and non-monetary meetings',()=>{
 const rs=parseEcbSchedule(row('16/12/2026','monetary policy meeting in Frankfurt (Day 1)')+row('17/12/2026',meeting)+row('24/02/2027','non-monetary policy meeting (virtual)')+row('04/02/2027',meeting));
 assert.deepEqual(rs.map(r=>r.date),['2026-12-17','2027-02-04']);
 assert.ok(rs.every(r=>r.utc===null&&r.provider==='ECB'&&r.currency==='EUR'&&r.url===ECB_CALENDAR&&!r.actual&&!r.forecast));
});
test('rejects impossible dates and absent supported events',()=>{assert.throws(()=>parseEcbSchedule(row('31/02/2027',meeting)));assert.throws(()=>parseEcbSchedule('<html>unavailable</html>'));});
test('exact duplicate date merges, independent sources and prior release evidence preserved',()=>{
 const rows=parseEcbSchedule(row('17/12/2026',meeting)+row('17/12/2026',meeting)+row('04/02/2027',meeting));
 const existing={...rows[0],uid:undefined,actual:{value:'fixture',source:ECB_CALENDAR}};
 const other={...existing,provider:'Other'};
 const merged=mergeEcbSchedule([existing,other],rows);
 assert.equal(merged.length,3);assert.equal(merged[0].actual.value,'fixture');assert.equal(merged[0].uid,rows[0].uid);assert.equal(merged[1],other);
});
