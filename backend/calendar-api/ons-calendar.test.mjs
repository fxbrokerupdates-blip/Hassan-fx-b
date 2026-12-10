import {test} from 'node:test';
import assert from 'node:assert/strict';
import {onsFeed,parseOnsCalendar} from './ons-calendar.mjs';
const row=(uri,title,extra={})=>({uri:'/releases/'+uri,description:{title,release_date:'2027-01-20T07:00:00Z',finalised:true,language:'en',...extra}});
const raw=rows=>JSON.stringify({breakdown:{total:rows.length},releases:rows});
test('only selected economic indicators, GBP and official provenance',()=>{
 const rows=parseOnsCalendar(raw([row('cpi','Consumer price inflation, UK: December 2026'),row('other','Crime in England and Wales'),row('gdp','GDP monthly estimate, UK: November 2026')]));
 assert.equal(rows.length,2);
 assert.equal(rows[0].currency,'GBP');
 assert.equal(rows[0].utc,'2027-01-20T07:00:00.000Z');
 assert.equal(rows[0].url,'https://www.ons.gov.uk/releases/cpi');
 assert.equal(rows[0].actual,undefined);
});
test('unconfirmed or postponed times suppressed; cancellation preserved',()=>{
 const rows=parseOnsCalendar(raw([row('cpi','Consumer price inflation, UK: December 2026',{finalised:false}),row('gdp','GDP monthly estimate, UK: November 2026',{postponed:true}),row('retail','Retail sales, Great Britain: December 2026',{cancelled:true})]));
 assert.equal(rows[0].utc,null);assert.equal(rows[1].utc,null);assert.equal(rows[2].cancelled,true);
});
test('duplicate, unsafe paths, invalid timestamps rejected',()=>{
 const good=row('cpi','Consumer price inflation, UK: December 2026');
 assert.throws(()=>parseOnsCalendar(raw([good,good])));
 assert.throws(()=>parseOnsCalendar(raw([{...good,uri:'//example.org'}])));
 assert.throws(()=>parseOnsCalendar(raw([row('cpi',good.description.title,{release_date:'2027-01-20T07:00:00'})])));
});
test('bounded official query uses supported filters',()=>{
 const url=new URL(onsFeed(new Date('2026-12-10T00:00:00Z'),'type-published'));
 assert.equal(url.origin,'https://api.beta.ons.gov.uk');
 assert.equal(url.searchParams.get('release-type'),'type-published');
 assert.equal(url.searchParams.get('fromDate'),'2026-11-09');
 assert.equal(url.searchParams.get('toDate'),'2027-02-09');
});

test('companion time series are not separate market releases',()=>{
 const rows=parseOnsCalendar(raw([row('cpi','Consumer price inflation, UK: December 2026'),row('cpiseries','Consumer price inflation, UK: December 2026 time series'),row('gdpseries','GDP quarterly national accounts, UK: July to September 2026 timeseries')]));
 assert.equal(rows.length,1);assert.equal(rows[0].uid,'ons:/releases/cpi');
});
