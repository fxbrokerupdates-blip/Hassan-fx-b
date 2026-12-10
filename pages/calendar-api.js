/* Public calendar client for GitHub Pages. No credentials or third-party iframe. */
(function(){
'use strict';
const endpoint='https://fx-broker-calendar-api.vercel.app/api/calendar/public';
const states=new WeakMap();
const countryMap={us:'USD',eu:'EUR',gb:'GBP',jp:'JPY',au:'AUD',ca:'CAD',ch:'CHF',nz:'NZD',cn:'CNY'};
const zones=[['Asia/Kuala_Lumpur','Malaysia (MYT)'],['Asia/Karachi','Pakistan (PKT)'],['UTC','UTC'],['America/New_York','New York'],['Europe/London','London']];
const make=(tag,text)=>{const e=document.createElement(tag);if(text!==undefined)e.textContent=text;return e};
const dateKey=(d,zone)=>new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d).filter(p=>['year','month','day'].includes(p.type)).sort((a,b)=>['year','month','day'].indexOf(a.type)-['year','month','day'].indexOf(b.type)).map(p=>p.value).join('-');
const shift=(d,n)=>new Date(Date.parse(d+'T00:00:00Z')+n*86400000).toISOString().slice(0,10);
function range(rows,mode,zone,now){
 const today=dateKey(now,zone),monday=shift(today,-((new Date(today+'T00:00:00Z').getUTCDay()+6)%7));
 const bounds=mode==='today'?[today,today]:mode==='tomorrow'?[shift(today,1),shift(today,1)]:mode==='week'?[monday,shift(monday,6)]:mode==='next-week'?[shift(monday,7),shift(monday,13)]:null;
 return rows.filter(e=>{const d=e.utc?dateKey(new Date(e.utc),zone):e.date;return !bounds||d>=bounds[0]&&d<=bounds[1]});
}
function valid(e){return e&&/^\d{4}-\d{2}-\d{2}$/.test(e.date)&&Number.isFinite(Date.parse(e.date))&&(!e.utc||Number.isFinite(Date.parse(e.utc)))&&Object.values(countryMap).includes(e.currency)&&['High','Medium','Low'].includes(e.impact)&&typeof e.name==='string'&&typeof e.provider==='string'}
function link(url,label){try{const u=new URL(url);if(u.protocol==='https:'){const a=make('a',label);a.href=u.href;a.target='_blank';a.rel='noopener noreferrer';return a}}catch{}return make('span',label)}
function addValue(tr,v){const td=make('td');td.append(v&&typeof v.value==='string'?link(v.source,v.value):make('span','—'));tr.append(td)}
function mount(host,filters,force=false){
 if(!host)return;
 let s=states.get(host);
 if(!s){
  const toolbar=make('div');toolbar.className='ec-toolbar';const dates=make('select'),zone=make('select');dates.setAttribute('aria-label','Calendar date range');zone.setAttribute('aria-label','Calendar timezone');
  for(const [v,t] of [['today','Today'],['tomorrow','Tomorrow'],['week','This week'],['next-week','Next week'],['all','All dates']]){const o=make('option',t);o.value=v;dates.append(o)}
  for(const [v,t] of zones){const o=make('option',t);o.value=v;zone.append(o)}
  dates.value='week';toolbar.append(dates,zone);const status=make('p','Loading FX Broker Updates calendar…');status.setAttribute('role','status');status.className='ec-provider-note';
  const tableWrap=make('div');tableWrap.className='fx-native-calendar-scroll';tableWrap.tabIndex=0;tableWrap.setAttribute('role','region');tableWrap.setAttribute('aria-label','Economic releases table, scroll horizontally if needed');host.replaceChildren(toolbar,status,tableWrap);
  s={dates,zone,status,tableWrap,rows:[],filters,loading:false,loaded:false,lastSuccess:null,lastAttempt:0,meta:null};states.set(host,s);
  const paint=()=>{if(!host.isConnected)return;const now=new Date(),rows=range(s.rows,s.dates.value,s.zone.value,now).filter(e=>(s.filters.country==='all'||e.currency===countryMap[s.filters.country])&&(s.filters.impact==='all'||s.filters.impact==='high'&&e.impact==='High'||s.filters.impact==='medium-high'&&e.impact!=='Low')).sort((a,b)=>(a.utc||a.date).localeCompare(b.utc||b.date));
   const table=make('table'),thead=make('thead'),hr=make('tr');table.className='fx-native-calendar-table';const cols=make('colgroup');for(const key of ['time','currency','impact','event','actual','forecast','previous','revised']){const col=make('col');col.className='fx-ec-col-'+key;cols.append(col)}table.append(cols);for(const label of ['Date / Time','Currency','Impact','Event','Actual','Forecast','Previous','Revised']){const th=make('th',label);th.scope='col';hr.append(th)}thead.append(hr);table.append(thead);const body=make('tbody');
   for(const e of rows){const tr=make('tr'),time=make('td');const d=e.utc?new Date(e.utc):null;time.append(make('strong',d?new Intl.DateTimeFormat('en-GB',{timeZone:s.zone.value,hour:'2-digit',minute:'2-digit',hour12:false}).format(d):'TBC'),make('small',d?dateKey(d,s.zone.value):e.date));if(d&&!e.cancelled&&!e.scheduleUnconfirmed&&d>now){const remain=Math.ceil((d-now)/1000);const countdown=make('small',remain<3600?Math.floor(remain/60)+'m '+remain%60+'s':Math.floor(remain/3600)+'h '+Math.floor(remain%3600/60)+'m');countdown.dataset.calendarDue=String(d.getTime());time.append(countdown)}tr.append(time,make('td',e.currency));const impact=make('td'),badge=make('span',e.impact);badge.className='fx-ec-impact '+e.impact.toLowerCase();impact.append(badge);tr.append(impact);const name=make('td');name.className='fx-ec-event';name.append(link(e.url,e.name),make('small',e.provider+(e.cancelled?' · Cancelled':e.scheduleUnconfirmed?' · Time unconfirmed':'')));tr.append(name);const released=!e.cancelled&&(!d||d<=now);addValue(tr,released?e.actual:null);addValue(tr,e.forecast);addValue(tr,e.previous);addValue(tr,released?e.revisedPrevious:null);body.append(tr)}
   table.append(body);s.tableWrap.replaceChildren(rows.length?table:make('p',s.loaded?'No published events for these filters.':'Calendar data not yet available.'));
  };s.paint=paint;dates.onchange=paint;zone.onchange=paint;
  s.load=async()=>{if(s.loading||!host.isConnected)return;s.loading=true;s.lastAttempt=Date.now();const ac=new AbortController(),timeout=setTimeout(()=>ac.abort(),12000);try{const res=await fetch(endpoint,{credentials:'omit',signal:ac.signal,cache:'no-store'});if(!res.ok)throw Error('API unavailable');const data=await res.json();if(data.schema!==1||!Array.isArray(data.events)||data.events.length>1000||!Number.isFinite(Date.parse(data.generatedAt)))throw Error('Invalid calendar response');if(!host.isConnected)return;s.rows=data.events.filter(valid);s.loaded=true;s.lastSuccess=new Date();s.meta=data;s.status.textContent=(data.mode==='curated-only'?'Dated official schedule snapshot · live feed not active · ':'Official-source schedule · ')+'response '+new Date(data.generatedAt).toLocaleString()+' · curated snapshot '+String(data.scheduleChecked||'unknown')+' · BLS '+String(data.sourceHealth?.BLS?.status||'unknown')+' · BEA '+String(data.sourceHealth?.BEA?.status||'unknown')+'. Not a live-release speed guarantee.';paint()}catch{if(host.isConnected){s.status.textContent=s.loaded?'Refresh unavailable; showing last received official snapshot (may be stale).':'FX Broker Updates API unavailable. See official schedule reference below.';paint()}}finally{clearTimeout(timeout);s.loading=false}};
  const timer=setInterval(()=>{if(!host.isConnected){clearInterval(timer);return}for(const item of host.querySelectorAll('[data-calendar-due]')){const remain=Math.ceil((Number(item.dataset.calendarDue)-Date.now())/1000);item.textContent=remain<=0?'Awaiting release':remain<3600?Math.floor(remain/60)+'m '+remain%60+'s':Math.floor(remain/3600)+'h '+Math.floor(remain%3600/60)+'m';}if(Date.now()-s.lastAttempt>=60000)s.load()},1000);
 }
 s.filters=filters;s.paint();if(force||!s.loaded)s.load();
}
window.FXCalendar=Object.freeze({mount});
})();
