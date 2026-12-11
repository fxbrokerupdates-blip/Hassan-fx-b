import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const code=readFileSync(new URL('./calendar-api.js',import.meta.url),'utf8').replace('window.FXCalendar=Object.freeze({mount});','window.testReleaseState=releaseState;');
const context={window:{}};runInNewContext(code,context);
const now=Date.parse('2026-12-12T00:00:00Z'),past='2026-12-11T13:30:00Z',future='2026-12-14T13:30:00Z';
for(const [e,want] of [[{cancelled:true},'Cancelled'],[{scheduleStatus:'postponed'},'Delayed'],[{scheduleStatus:'tentative'},'Tentative'],[{providerStatus:'tentative',utc:future,scheduleUnconfirmed:true},'Tentative'],[{scheduleStatus:'all_day'},'All Day'],[{scheduleStatus:'all_day',actual:{value:'1%'}},'Released'],[{utc:future},'Upcoming'],[{utc:past,actual:{value:'1%'}},'Released'],[{utc:past},'Awaiting result'],[{utc:future,scheduleUnconfirmed:true},'Time unconfirmed'],[{},'Time pending']])test(want,()=>assert.equal(context.window.testReleaseState(e,now),want));
