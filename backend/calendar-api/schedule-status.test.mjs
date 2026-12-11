import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseBlsCalendar,parseBeaCalendar} from './official-calendar.mjs';
import {parseOnsCalendar} from './ons-calendar.mjs';
function ics(dt,status,title='Consumer Price Index December 2026'){
 return ['BEGIN:VCALENDAR','BEGIN:VEVENT','UID:test-release','SUMMARY:'+title,'DTSTART'+dt,'STATUS:'+status,'END:VEVENT','END:VCALENDAR'].join('\r\n');
}
for(const [dt,status,expected,utc] of [
 [';TZID=America/New_York:20261211T083000','CONFIRMED','scheduled','2026-12-11T13:30:00.000Z'],
 [';TZID=America/New_York:20260710T083000','CONFIRMED','scheduled','2026-07-10T12:30:00.000Z'],
 [';VALUE=DATE:20261211','CONFIRMED','all_day',null],
 [';TZID=America/New_York:20261211T083000','TENTATIVE','tentative',null],
 [';TZID=America/New_York:20261211T083000','CANCELLED','cancelled','2026-12-11T13:30:00.000Z']
]) test('BLS '+dt+' '+status,()=>{const [e]=parseBlsCalendar(ics(dt,status));assert.equal(e.scheduleStatus,expected);assert.equal(e.utc,utc);assert.equal(e.cancelled,status==='CANCELLED')});
test('BEA confirmed UTC retains release precision',()=>{const [e]=parseBeaCalendar(ics(':20261211T133000Z','CONFIRMED','Personal Income and Outlays, November 2026'));assert.equal(e.scheduleStatus,'scheduled');assert.equal(e.utc,'2026-12-11T13:30:00.000Z')});
for(const [flags,expected,timed] of [
 [{finalised:true},'scheduled',true],[{finalised:false},'tentative',false],
 [{finalised:true,postponed:true},'postponed',false],[{finalised:true,cancelled:true},'cancelled',true]
])test('ONS '+expected,()=>{const [e]=parseOnsCalendar(JSON.stringify({breakdown:{total:1},releases:[{uri:'/releases/test',description:{title:'GDP monthly estimate, UK: October 2026',release_date:'2026-12-11T07:00:00Z',...flags}}]}));assert.equal(e.scheduleStatus,expected);assert.equal(!!e.utc,timed)});

import {publicOfficialEvent} from './api/calendar/public.mjs';
test('public official event drops unrecognized collector details while preserving release evidence',()=>{
 const event={date:'2026-12-11',utc:'2026-12-11T13:30:00.000Z',currency:'USD',name:'Test release',provider:'BLS',impact:'High',reference:'2026-11',url:'https://www.bls.gov/',scheduleStatus:'scheduled',attribution:'Required credit',license:'https://example.test/license',uid:'private-id',sequence:3,diagnostics:{internal:true},scheduleSource:'https://example.test/internal',actual:{value:'2.5%',source:'https://www.bls.gov/',metric:'Test measure',note:'Original release',internal:'fixture-only'},previous:{value:'2.3%',source:'https://www.bls.gov/'}};
 assert.deepEqual(publicOfficialEvent(event),{date:event.date,utc:event.utc,currency:event.currency,name:event.name,provider:event.provider,impact:event.impact,reference:event.reference,url:event.url,scheduleStatus:event.scheduleStatus,attribution:event.attribution,license:event.license,actual:{value:'2.5%',source:event.actual.source,metric:'Test measure',note:'Original release'},previous:{value:'2.3%',source:event.previous.source}});
 assert.equal(event.actual.internal,'fixture-only');
});
