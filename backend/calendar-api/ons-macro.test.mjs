import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseOnsMacro,macroBulletinLink,mergeOnsMacro,archiveOnsMacro,reconcileOnsVintages} from './ons-macro.mjs';
const now=new Date('2026-12-10T15:00:00Z');
const release=(name,date='2026-11-12')=>({name,date,utc:date+'T07:00:00.000Z',currency:'GBP',provider:'ONS'});
const wrap=(date,body,tail='')=>'<p>Release date: '+date+'</p><h2>1. Main points</h2><p>'+body+'</p>Back to table of contents '+tail;
const gdp=release('GDP monthly estimate, UK: September 2026'),gdpUrl='https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/september2026';
test('exact monthly GDP with zero revision',()=>{const h=wrap('12 November 2026','Monthly GDP grew by 0.2% in September 2026, after showing no growth in August 2026 (revised down from a 0.1% growth in our previous publication).');const [e]=parseOnsMacro(h,gdpUrl,gdp,now);assert.equal(e.actual.value,'0.2%');assert.equal(e.previous.value,'0.1%');assert.equal(e.revisedPrevious.value,'0.0%');assert.equal(archiveOnsMacro([e],now).length,3);assert.equal(mergeOnsMacro([e],[e]).length,1);assert.equal(macroBulletinLink('<a href="'+gdpUrl+'">release</a>',gdp),gdpUrl);});
test('retail volumes and signed prior revision',()=>{const r=release('Retail sales, Great Britain: October 2026','2026-11-20'),u='https://www.ons.gov.uk/businessindustryandtrade/retailindustry/bulletins/retailsales/october2026',h=wrap('20 November 2026','Retail sales volumes are estimated to have risen by 0.7% in October 2026. This follows a fall of 0.6% in September 2026 (revised down from a 0.4% fall in our previous bulletin).','In October 2026, sales volumes: rose by 0.7% over the month, following a fall of 0.6% in September 2026 rose by 2.3% compared with October 2025');const e=parseOnsMacro(h,u,r,now);assert.equal(e.length,2);assert.equal(e[0].previous.value,'-0.4%');assert.equal(e[0].revisedPrevious.value,'-0.6%');assert.equal(e[1].actual.value,'2.3%');});
test('quarterly GDP separate quarter and annual metrics',()=>{const r=release('GDP first quarterly estimate, UK: July to September 2026'),u='https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpfirstquarterlyestimateuk/julytoseptember2026',h=wrap('12 November 2026','UK real gross domestic product (GDP) is estimated to have increased by 0.7% in Quarter 3 (July to Sept) 2026, following growth of 0.5% in Quarter 2 (Apr to June) 2026. GDP is estimated to be 1.9% higher compared with the same quarter a year ago.');const e=parseOnsMacro(h,u,r,now);assert.equal(e.length,2);assert.equal(e[0].actual.value,'0.7%');assert.equal(e[0].previous.value,'0.5%');assert.equal(e[1].actual.value,'1.9%');assert.equal(e[0].reference,'2026-Q3');});
test('reject future, wrong bulletin, or incorrect release date',()=>{const h=wrap('12 November 2026','Monthly GDP grew by 0.2% in September 2026.');assert.throws(()=>parseOnsMacro(h,gdpUrl,gdp,new Date('2026-11-01Z')));assert.throws(()=>parseOnsMacro(h,gdpUrl.replace('september','october'),gdp,now));assert.throws(()=>parseOnsMacro(h.replace('12 November','13 November'),gdpUrl,gdp,now));});

test('December 11 publisher zero-growth wording, exact October result and September prior',()=>{const r=release('GDP monthly estimate, UK: October 2026','2026-12-11'),u=gdpUrl.replace('september','october'),h=wrap('11 December 2026','In the three months to October 2026: Real gross domestic product (GDP) grew by 0.6%. In the month to October 2026: Monthly GDP saw no growth in October 2026; this follows a 0.2% growth in September 2026 and no growth in August 2026.');const [e]=parseOnsMacro(h,u,r,new Date('2026-12-11T07:30:00Z'));assert.equal(e.actual.value,'0.0%');assert.equal(e.previous.value,'0.2%');assert.equal(e.reference,'2026-10');assert.equal(e.revisedPrevious,undefined);});

test('recover independent rolling GDP and output measures only with exact publication period',()=>{
 const r=release('GDP monthly estimate, UK: October 2026','2026-12-11'),u=gdpUrl.replace('september','october');
 const h=wrap('11 December 2026','Monthly GDP saw no growth in October 2026; this follows a 0.2% growth in September 2026. There was a growth of 0.3% in production and 0.7% in construction in October 2026; these were offset by a fall in services.','Figure 1: Real GDP grew by 0.6% in the three months to October 2026, following a growth of 0.7% in the three months to September 2026');
 const stamp=new Date('2026-12-11T08:00:00Z'),rows=parseOnsMacro(h,u,r,stamp);
 const get=k=>rows.find(e=>e.series_key===k);
 assert.equal(get('uk-gdp-3m3m').actual.value,'0.6%');assert.equal(get('uk-gdp-3m3m').previous.value,'0.7%');
 assert.equal(get('uk-industrial-production-mom').actual.value,'0.3%');assert.equal(get('uk-construction-output-mom').actual.value,'0.7%');
 assert.equal(mergeOnsMacro([],rows).find(e=>e.series_key==='uk-gdp-3m3m').reference,'2026-10');
 assert.ok(!parseOnsMacro(h.replace('in the three months to October 2026','in the three months to November 2026'),u,r,stamp).some(e=>e.series_key==='uk-gdp-3m3m'));
});
test('original previous values and revised values retain separate sources in exact consecutive vintages',()=>{
 const metric='GDP, month on month',base={provider:'ONS',currency:'GBP',series_key:'uk-gdp-mom',release_stage:'initial',name:'GDP — September (month on month)'};
 const a={...base,reference:'2026-09',utc:'2026-11-12T07:00:00Z',url:gdpUrl,actual:{value:'0.3%',source:gdpUrl,metric}};
 const b={...base,reference:'2026-10',utc:'2026-12-11T07:00:00Z',url:gdpUrl.replace('september','october'),actual:{value:'0.0%',source:gdpUrl.replace('september','october'),metric},previous:{value:'0.2%',source:gdpUrl.replace('september','october'),metric}};
 const e=reconcileOnsVintages([a,b])[1];assert.equal(e.previous.value,'0.3%');assert.equal(e.revisedPrevious.value,'0.2%');assert.equal(e.previous.source,a.url);
 const archived=archiveOnsMacro([a,b],new Date('2026-12-12'));assert.equal(archived.find(x=>x.reference_period==='2026-10'&&x.value_kind==='previous').source_url,a.url);
 assert.equal(reconcileOnsVintages([{...a,reference:'2026-08'},b])[1].revisedPrevious,undefined);
});

test('monthly GDP year-on-year is recovered only from exact same-month annual comparison',()=>{
 const r=release('GDP monthly estimate, UK: October 2026','2026-12-11'),u=gdpUrl.replace('september','october'),t=new Date('2026-12-11T08:00:00Z');
 const h=wrap('11 December 2026','Monthly GDP saw no growth in October 2026; this follows a 0.2% growth in September 2026.','Compared with the same month a year ago, GDP in October 2026 is estimated to be 2.2% higher than October 2025.');
 const get=raw=>parseOnsMacro(raw,u,r,t).find(e=>e.series_key==='uk-gdp-monthly-yoy');
 assert.equal(get(h).actual.value,'2.2%');assert.equal(get(h.replace('higher','lower')).actual.value,'-2.2%');
 assert.equal(get(h.replace('than October 2025','than October 2024')),undefined);
});
