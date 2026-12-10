import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseRbaSchedule,mergeRbaSchedule,RBA_SCHEDULE} from './rba-calendar.mjs';
const table=(year,rows)=>'<table><caption>Board meeting schedules '+year+'</caption><tr><th>Month</th><th>Monetary Policy Board</th><th>Payments System Board</th></tr>'+rows+'</table>';
const row=(m,p,s='')=>'<tr><th>'+m+'</th><td>'+p+'</td><td>'+s+'</td></tr>';
test('final day only, correct year and attribution, no PSB dates or assumed time',()=>{const rs=parseRbaSchedule(table(2026,row('December','7&ndash;8 December'))+table(2027,row('February','8–9 February','24 February')+row('March','22–23 March')));assert.deepEqual(rs.map(r=>r.date),['2026-12-08','2027-02-09','2027-03-23']);assert.equal(rs[1].attribution,'Source: Reserve Bank of Australia 2027');assert.ok(rs.every(r=>r.utc===null&&r.url===RBA_SCHEDULE&&!r.actual));});
test('reject invalid or unknown schedule',()=>{assert.throws(()=>parseRbaSchedule(table(2027,row('February','30–31 February'))));assert.throws(()=>parseRbaSchedule('<html>unavailable</html>'));});
test('preserves actual and exact time on existing same-day event',()=>{const [r]=parseRbaSchedule(table(2026,row('December','7–8 December')));const e={...r,utc:'2026-12-08T03:30:00Z',actual:{value:'fixture'}};const merged=mergeRbaSchedule([e],[r]);assert.equal(merged.length,1);assert.equal(merged[0].actual.value,'fixture');assert.equal(merged[0].utc,e.utc);});

test('official cross-month meeting dates preserve the final day',()=>{assert.equal(parseRbaSchedule(table(2027,row('August','31 July–1 August')))[0].date,'2027-08-01');assert.throws(()=>parseRbaSchedule(table(2027,row('August','30 July–1 August'))));});
