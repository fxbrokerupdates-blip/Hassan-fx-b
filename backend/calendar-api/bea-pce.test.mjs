import {test} from 'node:test';
import assert from 'node:assert/strict';
import {findPceLinks,parsePce,enrichPce,archivePce,priorPceLink,comparePceVintages} from './bea-pce.mjs';
const url='https://www.bea.gov/news/2026/personal-income-and-outlays-october-2026',now=new Date('2026-12-10T13:30:00Z');
const table=[['','September','October'],['Current-dollar personal income','0.3','0.7'],['Current-dollar DPI','0.3','0.8'],['Real DPI','-0.2','0.5'],['Current-dollar PCE','0.6','0.3'],['Real PCE','0.1','0.0'],['PCE price index','0.5','0.3'],['PCE price index excluding food and energy','0.3','0.3']];
const html='<h1>Personal Income and Outlays, October 2026</h1><p>EMBARGOED UNTIL RELEASE AT 8:30 a.m. EST, Wednesday, November 25, 2026</p><p>From the same month one year ago, the PCE price index for October increased 3.8 percent. Excluding food and energy, the PCE price index increased 3.3 percent from one year ago.</p><table><thead><tr><th>Personal Income and Related Measures<br>[Percent change from preceding month]</th></tr></thead><tbody>'+table.map(r=>'<tr>'+r.map(c=>'<td>'+c+'</td>').join('')+'</tr>').join('')+'</tbody></table>';
test('safe link discovery',()=>{assert.deepEqual(findPceLinks('<a href="'+url+'">release</a><a href="https://evil.test/news/2026/personal-income-and-outlays-october-2026">bad</a>'),[url]);});
test('original release yields nine distinct measures and seven prior values',()=>{const rows=parsePce(html,url,now);assert.equal(rows.length,9);assert.equal(rows.find(r=>r.series_key==='pce-price-yoy').actual.value,'3.8%');assert.equal(rows.find(r=>r.series_key==='pce-price-mom').previous.value,'0.5%');assert.equal(rows.find(r=>r.series_key==='core-pce-price-yoy').actual.value,'3.3%');assert.equal(rows[0].utc,'2026-11-25T13:30:00.000Z');assert.equal(archivePce(rows,now).length,16);});
test('reject invalid period, future and inconsistent timezone',()=>{assert.throws(()=>parsePce(html,url.replace('october','september'),now));assert.throws(()=>parsePce(html,url,new Date('2026-11-01Z')));assert.throws(()=>parsePce(html.replace('EST','EDT'),url,now));});
test('merge exact official metric only, preserve existing previous evidence',()=>{const rows=parsePce(html,url,now);const r=rows.find(x=>x.series_key==='pce-price-yoy'),old={...r,utc:'2026-11-25T13:30:00Z',previous:{value:'3.6%',source:'https://www.bea.gov/news/2026/personal-income-and-outlays-september-2026'}};const out=enrichPce([old],rows,now);assert.equal(out.length,9);assert.equal(out.find(x=>x.name===r.name).previous.value,'3.6%');});

test('exact preceding vintage only; revised previous remains distinct from original',()=>{
 const current=parsePce(html,url,now),priorUrl='https://www.bea.gov/news/2026/personal-income-and-outlays-september-2026';
 assert.equal(priorPceLink(current,[url,priorUrl]),priorUrl);
 const target=current.find(r=>r.series_key==='personal-income-mom');
 const prior={...target,reference:'2026-09',utc:'2026-10-29T12:30:00.000Z',actual:{...target.actual,value:'0.2%',source:priorUrl}};
 const r=comparePceVintages([target],[prior])[0];
 assert.equal(r.previous.value,'0.2%');assert.equal(r.revisedPrevious.value,'0.3%');assert.equal(r.revisedPrevious.source,url);
 assert.equal(comparePceVintages([target],[{...prior,reference:'2026-08'}])[0].revisedPrevious,undefined);
});
