import {regionalVintageRows} from '../backend/calendar-api/history/public-archive-regional-vintages.mjs';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const marker='window.FXCalendar=Object.freeze({mount});';
const source=readFileSync(new URL('./calendar-api.js',import.meta.url),'utf8');
assert.ok(source.includes(marker));
const context={window:{}};
runInNewContext(source.replace(marker,'window.recovery={chooseArchiveSnapshot,archiveRetryMs,reconcileBeaPrevious,retainedCalendarRows,historyRows};'),context);
const {chooseArchiveSnapshot:choose,archiveRetryMs:retry}=context.window.recovery;
// Opaque objects exercise cache mechanics, not fabricated economic observations.
const snapshot=(source,count)=>({source,rows:Array.from({length:count},()=>({}))});
test('initial fallback retries promptly',()=>{const s=choose(null,snapshot('static',2));assert.equal(s.cached,false);assert.equal(retry(s),60000);});
test('smaller fallback cannot replace verified database archive',()=>{const s=choose(snapshot('database',3),snapshot('github',2));assert.equal(s.source,'database');assert.equal(s.rows.length,3);assert.equal(s.cached,true);assert.equal(retry(s),60000);});
test('complete failure marks retained cache stale',()=>{const s=choose(snapshot('database',3),null);assert.equal(s.cached,true);assert.equal(s.rows.length,3);assert.equal(retry(s),60000);assert.equal(choose(null,null),null);});
test('recovered database clears stale flag and restores normal polling',()=>{const s=choose({...snapshot('database',3),cached:true},snapshot('database',3));assert.equal(s.cached,false);assert.equal(retry(s),900000);});
test('lagging database does not erase larger fallback',()=>{const s=choose(snapshot('github',4),snapshot('database',3));assert.equal(s.source,'github');assert.equal(s.cached,true);assert.equal(s.rows.length,4);});

test('verified BEA original and revised vintages remain separately visible',()=>{
 const {reconcileBeaPrevious:resolve,retainedCalendarRows:retained,historyRows:history}=context.window.recovery;
 const sept='https://www.bea.gov/news/2026/personal-income-and-outlays-september-2026';
 const oct='https://www.bea.gov/news/2026/personal-income-and-outlays-october-2026';
 const now=Date.parse('2026-12-12T00:00:00Z');
 // Values and publisher URLs from the isolated official archive verified on 12 December.
 for(const [series_key,metric,original,revised,actual] of [
 ['disposable-income-mom','Disposable personal income, month on month','0.2%','0.3%','0.8%'],
 ['personal-income-mom','Personal income, month on month','0.2%','0.3%','0.7%'],
 ['personal-spending-mom','Personal spending, month on month','0.5%','0.6%','0.3%'],
 ['real-disposable-income-mom','Real disposable personal income, month on month','-0.3%','-0.2%','0.5%'],
 ['real-spending-mom','Real personal spending, month on month','0.0%','0.1%','0.0%']]){
  const make=(period,kind,value,source)=>({provider:'BEA',currency:'USD',series_key,metric,reference_period:period,release_stage:'initial',released_at:period==='2026-09'?'2026-10-29T12:30:00Z':'2026-11-25T13:30:00Z',value_kind:kind,value_text:value,source_url:source});
  const rows=[make('2026-09','actual',original,sept),make('2026-10','actual',actual,oct),make('2026-10','previous',original,sept),make('2026-10','previous',revised,oct),make('2026-10','revised_previous',revised,oct)];
  const data={schema:1,mode:'dated-official-archive-snapshot',asOf:'2026-12-11',rows};
  assert.equal(resolve(rows).length,4);assert.equal(rows.length,5);
  const row=retained(data,[],now).find(r=>r.reference==='2026-10');
  assert.equal(row.previous.value,original);assert.equal(row.revisedPrevious.value,revised);
  const h=history(data,row,now).find(r=>r.period==='2026-10');
  assert.equal(h.previous.value,original);assert.equal(h.revised_previous.value,revised);
  assert.equal(resolve(rows.slice(1)).length,4,'missing prior actual must keep both conflicting values');
  const ambiguous={...data,rows:rows.slice(1)};
  assert.equal(retained(ambiguous,[],now)[0].previous,undefined);
 }
});

test('regional genuine release vintages render and produce two dated history points',()=>{
 const now=Date.parse('2026-12-12T00:00:00Z');const rows=regionalVintageRows(new Date(now));const data={schema:1,mode:'dated-official-archive-snapshot',asOf:'2026-12-12',rows};
 const {retainedCalendarRows:retained,historyRows:history}=context.window.recovery;
 const visible=retained(data,[],now);assert.equal(visible.length,14);
 for(const [currency,metric,actual,previous] of [['NZD','New Zealand CPI, year on year','3.7%','4.1%'],['JPY','Japan CPI, all items, year on year','2.3%','2.1%'],['CHF','Swiss CPI, year on year','1.4%','1.5%']]){
  const series=visible.filter(e=>e.currency===currency&&e.actual?.metric===metric).sort((a,b)=>a.utc.localeCompare(b.utc));assert.equal(series.length,2);assert.equal(series[1].actual.value,actual);assert.equal(series[1].previous.value,previous);assert.equal(series[1].forecast,undefined);const points=history(data,series[1],now);assert.equal(points.length,2);assert.equal(points[1].actual.value,actual);assert.equal(points[1].previous.value,previous);
 }
});
