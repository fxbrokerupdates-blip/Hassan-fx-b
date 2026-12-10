import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseBlsRelease,attachBlsActuals,BLS_RELEASES} from './bls-actuals.mjs';
const wrap=(title,body,date='December 4, 2026')=>'<pre>Transmission of material is embargoed until 8:30 a.m. (ET) Friday, '+date+'\n'+title+'\n'+body+'</pre>';
test('CPI signed monthly change and exact reference',()=>{
 const r=parseBlsRelease('cpi',wrap('CONSUMER PRICE INDEX - NOVEMBER 2026','The Consumer Price Index for All Urban Consumers (CPI-U) decreased 0.2 percent on a seasonally adjusted basis in November.','December 10, 2026'));
 assert.equal(r.actual,'-0.2%');assert.equal(r.reference,'2026-11');assert.equal(r.date,'2026-12-10');
});
test('PPI monthly final demand, not annual or core',()=>{
 const r=parseBlsRelease('ppi',wrap('PRODUCER PRICE INDEXES - OCTOBER 2026','The Producer Price Index for final demand rose 0.3 percent in October, seasonally adjusted. On an unadjusted basis, the index increased 6.5 percent.','November 13, 2026'));
 assert.equal(r.actual,'0.3%');
});
test('NFP negative change and unemployment rate',()=>{
 const r=parseBlsRelease('empsit',wrap('THE EMPLOYMENT SITUATION - NOVEMBER 2026','Total nonfarm payroll employment was essentially unchanged in November (-6,000), and the unemployment rate changed little at 4.0 percent.'));
 assert.equal(r.actual,'-6000');assert.equal(r.unemployment,'4.0%');
});
test('NFP positive and negative directional wording',()=>{
 for(const [phrase,expected] of [['rose by 165,000','165000'],['fell by 20,000','-20000']]){
 const r=parseBlsRelease('empsit',wrap('THE EMPLOYMENT SITUATION - NOVEMBER 2026','Total nonfarm payroll employment '+phrase+' in November, and the unemployment rate was 4.0 percent.'));
 assert.equal(r.actual,expected);
 }
});
test('unsupported or mismatched source never fabricates actual',()=>{
 assert.throws(()=>parseBlsRelease('ppi',wrap('PRODUCER PRICE INDEXES - NOVEMBER 2026','The index for core goods rose 2 percent.')));
 const e={name:'Employment situation — November (NFP)',currency:'USD',provider:'BLS',reference:'2026-11',date:'2026-12-04',utc:'2026-12-04T13:30:00Z',uid:'test'};
 const r={kind:'empsit',reference:e.reference,date:e.date,actual:'-6000',unemployment:'4.0%',source:BLS_RELEASES.empsit,retrievedAt:'2026-12-04T13:35:00Z'};
 const now=new Date('2026-12-04T13:35:00Z');
 for(const x of [{...e,cancelled:true},{...e,reference:'2026-10'},{...e,date:'2026-12-05'},{...e,utc:'2026-12-04T14:00:00Z'}])assert.equal(attachBlsActuals([x],[r],now)[0].actual,undefined);
 const out=attachBlsActuals([e],[r],now);
 assert.equal(out[0].actual.value,'-6000');assert.equal(out[1].name,'Unemployment Rate');assert.equal(out[1].actual.value,'4.0%');assert.equal(out[0].actual.source,BLS_RELEASES.empsit);
});
