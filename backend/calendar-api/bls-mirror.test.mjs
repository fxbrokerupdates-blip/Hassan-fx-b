import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validateBlsMirror,blsMirrorEvents,validateBocMirror,bocMirrorEvents} from './bls-mirror.mjs';
const now=new Date('2026-12-11T10:30:00Z');
const row={provider:'BLS',currency:'USD',series_key:'us-cpi-mom',reference_period:'2026-11',release_stage:'initial',released_at:'2026-12-10T13:30:00Z',observed_at:'2026-12-11T10:00:00Z',value_kind:'actual',metric:'CPI-U all items, seasonally adjusted monthly change',value_text:'-0.1%',source_url:'https://www.bls.gov/news.release/archives/cpi_12102026.htm'};
test('official archive exact release, deduplication, missing data and field isolation',()=>{
 const rows=validateBlsMirror([row,row,{...row,value_kind:'previous',value_text:'0.4%'}],now);assert.equal(rows.length,2);
 const events=blsMirrorEvents(rows);assert.equal(events.length,1);assert.equal(events[0].actual.value,'-0.1%');assert.equal(events[0].previous.value,'0.4%');assert.equal(events[0].forecast,undefined);
 assert.equal(blsMirrorEvents(validateBlsMirror([row,{...row,value_text:'1.2%'}],now)).length,0);
});
test('reject wrong provider, metric, source, dates, historical forecasts or post-dated capture',()=>{
 for(const patch of [{provider:'Narwhal'},{metric:'CPI YoY'},{source_url:'https://evil.example'},{reference_period:'2026-01'},{released_at:'2026-12-10T14:30:00Z'},{value_kind:'forecast'},{observed_at:'2026-12-09T10:00:00Z'}])assert.throws(()=>validateBlsMirror([{...row,...patch}],now));
});

test('BOC original decision exact time, previous and source gates',()=>{
 const row={provider:'Bank of Canada',currency:'CAD',series_key:'overnight-rate-target',reference_period:'2026-12-09',release_stage:'decision',released_at:'2026-12-09T14:45:00Z',observed_at:'2026-12-11T09:00:00Z',value_kind:'actual',metric:'Announced target for overnight rate',value_text:'2.75%',source_url:'https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/'};
 const data=validateBocMirror([row,row,{...row,value_kind:'previous',value_text:'2.50%'}],now);
 assert.equal(data.length,2);const e=bocMirrorEvents(data);assert.equal(e.length,1);assert.equal(e[0].actual.value,'2.75%');assert.equal(e[0].previous.value,'2.50%');
 for(const patch of [{released_at:'2026-12-09T15:45:00Z'},{reference_period:'2026-12-10'},{value_kind:'forecast'},{source_url:'https://example.com'}])assert.throws(()=>validateBocMirror([{...row,...patch}],now));
});
