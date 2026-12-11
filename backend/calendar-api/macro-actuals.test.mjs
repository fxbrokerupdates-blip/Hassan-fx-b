import {test} from 'node:test';
import assert from 'node:assert/strict';
import {findGdpRelease,parseGdpRelease,parseBocPolicy,enrichOfficialMacro,BOC_POLICY,blsCpiArchive,parseBlsCpi,parseBlsCpiAll,mergeBlsCpi,bocPressUrl,parseBocPress} from './macro-actuals.mjs';
const path='/news/2026/gdp-second-estimate-and-corporate-profits-3rd-quarter-2026';
const url='https://www.bea.gov'+path;
const headline='GDP (Second Estimate) and Corporate Profits, 3rd Quarter 2026';
const raw='<h1>'+headline+'</h1><p>EMBARGOED UNTIL RELEASE AT 8:30 a.m. EST, Wednesday, November 25, 2026</p><p>Real gross domestic product (GDP) <a>decreased at an annual rate of 1.2 percent</a> in the third quarter of 2026.</p>';
const table='<table><tr><th>Date*</th><th>Target (%)</th><th>Change (%)</th></tr><tr><td>December 9, 2026</td><td>2.75</td><td>+0.25</td></tr><tr><td>October 28, 2026</td><td>2.50</td><td>+0.25</td></tr></table>';
test('discover exact national GDP publication only',()=>{assert.equal(findGdpRelease('<a href="'+path+'">'+headline+'</a>'),url);assert.throws(()=>findGdpRelease('<a href="https://evil.example'+path+'">'+headline+'</a>'));assert.throws(()=>findGdpRelease('<a href="'+path+'">GDP by County</a>'));});
test('GDP publication vintage and sign',()=>{const g=parseGdpRelease(raw,url);assert.equal(g.reference,'2026-Q3');assert.equal(g.stage,'second');assert.equal(g.date,'2026-11-25');assert.equal(g.actual.value,'-1.2% annualized');assert.throws(()=>parseGdpRelease(raw.replace('third quarter','second quarter'),url));});
test('Canada announced rate and previous rate, not effective date',()=>{const p=parseBocPolicy(table);assert.equal(p[0].date,'2026-12-09');assert.equal(p[0].actual.value,'2.75%');assert.equal(p[0].previous.value,'2.50%');assert.equal(p[0].actual.source,BOC_POLICY);assert.throws(()=>parseBocPolicy(table.replace('2.75','oops')));});
test('exact identity, time and cancellation gates',()=>{const g=parseGdpRelease(raw,url),p=parseBocPolicy(table),e={provider:'BEA',currency:'USD',name:'GDP — Q3 second estimate',reference:'2026-Q3',date:'2026-11-25',utc:'2026-11-25T13:30:00Z'},c={provider:'Bank of Canada',currency:'CAD',name:'Bank of Canada interest rate announcement',date:'2026-12-09',utc:'2026-12-09T14:45:00Z'},now=new Date('2026-12-10');const out=enrichOfficialMacro([e,c,{...e,cancelled:true},{...e,reference:'2025-Q3'},{...e,utc:'2026-12-11T00:00:00Z'},{...c,date:'2026-12-08'}],[g],p,now);assert.equal(out[0].actual.value,'-1.2% annualized');assert.equal(out[1].previous.value,'2.50%');for(const x of out.slice(2))assert.equal(x.actual,undefined);});

test('HTML entity and split GDP link markup from real publisher layout',()=>{const markup=raw.replace('product (GDP)','product (<strong>GDP</strong>)').replace('1.2 percent','1.2&#160;percent');assert.equal(parseGdpRelease(markup,url).actual.value,'-1.2% annualized');});
test('Canada table dates in semantic row header cells',()=>{const markup=table.replace('<td>December 9, 2026</td>','<th scope="row">December 9, 2026</th>').replace('<td>October 28, 2026</td>','<th scope="row">October 28, 2026</th>');assert.equal(parseBocPolicy(markup)[0].previous.value,'2.50%');});

test('December BLS exact CPI release monthly basis, prior period and cancellation',()=>{
 const release={provider:'BLS',currency:'USD',name:'CPI — November',date:'2026-12-10',utc:'2026-12-10T13:30:00Z',impact:'High'};
 const html='<p>8:30 a.m. (ET) Thursday, December 10, 2026 USDL-26-1764</p><h1>CONSUMER PRICE INDEX - NOVEMBER 2026</h1><p>The Consumer Price Index for All Urban Consumers (CPI-U) decreased 0.1 percent on a seasonally adjusted basis in November after rising 0.4 percent in October and 0.6 percent in September.</p>';
 const now=new Date('2026-12-11T08:00:00Z'),r=parseBlsCpi(html,release,now);
 assert.equal(r.actual.value,'-0.1%');assert.equal(r.previous.value,'0.4%');assert.equal(r.reference,'2026-11');assert.equal(r.url,blsCpiArchive(release.date));
 assert.equal(mergeBlsCpi([release,r],[r]).length,1);assert.equal(mergeBlsCpi([{...release,cancelled:true}],[r])[0].actual,undefined);
 assert.throws(()=>parseBlsCpi(html.replace('November 2026','December 2026').replace('NOVEMBER 2026','DECEMBER 2026'),release,now));assert.throws(()=>parseBlsCpi(html,{...release,cancelled:true},now));assert.throws(()=>parseBlsCpi(html,release,new Date('2026-12-10T12:00:00Z')));
});
test('Canada original press release: rate and prior computed from announced change, exact date required',()=>{
 const html='<h1>Bank of Canada raises the policy rate</h1><p>December 9, 2026</p><p>The Bank of Canada today increased its target for the overnight rate by 25 basis points to 2.75%, with the Bank Rate at 3% and the deposit rate at 2.70%.</p>';
 const r=parseBocPress(html,'2026-12-09');assert.equal(r.actual.value,'2.75%');assert.equal(r.previous.value,'2.50%');assert.equal(r.actual.source,bocPressUrl('2026-12-09'));assert.throws(()=>parseBocPress(html,'2026-12-10'));
});

test('official BLS generic schedule, timezone and distinct CPI measures',async()=>{
 const {parseBlsCalendar,mergeCollectedEvents}=await import('./official-calendar.mjs');
 const wrap=(d,uid)=>['BEGIN:VEVENT','UID:'+uid,'DTSTART;TZID=US-Eastern:'+d,'SUMMARY:Consumer Price Index','END:VEVENT'].join('\r\n');
 const rows=parseBlsCalendar(['BEGIN:VCALENDAR',wrap('20261110T083000','a'),wrap('20261210T083000','b'),'END:VCALENDAR'].join('\r\n'));
 assert.equal(rows.length,2);assert.equal(rows[1].name,'CPI');assert.equal(rows[1].reference,undefined);assert.equal(rows[1].utc,'2026-12-10T13:30:00.000Z');
 const release=rows[1],now=new Date('2026-12-11T08:00:00Z');
 const html='<p>Thursday, December 10, 2026 USDL-26-1764</p><h1>CONSUMER PRICE INDEX - NOVEMBER 2026</h1><p>The Consumer Price Index for All Urban Consumers (CPI-U) decreased 0.1 percent on a seasonally adjusted basis in November after rising 0.4 percent in October. Over the last 12 months, the all items index increased 3.7 percent before seasonal adjustment. The index for all items less food and energy rose 0.2 percent in November. The all items less food and energy index rose 2.9 percent over the year.</p>';
 const m=parseBlsCpiAll(html,release,now);assert.equal(m.length,4);assert.deepEqual(m.map(x=>x.actual.value),['-0.1%','3.7%','0.2%','2.9%']);assert.equal(m[1].previous,undefined);
 assert.equal(mergeBlsCpi([release],m).length,4);
 const curated={...release,genericSchedule:false,name:'CPI — November',reference:'2026-11'};
 const exact=mergeCollectedEvents([curated],[release]);assert.equal(exact.length,1);assert.equal(exact[0].reference,'2026-11');
 assert.throws(()=>parseBlsCpiAll(html.replace('NOVEMBER 2026','NOVEMBER 2025'),release,now));
});
