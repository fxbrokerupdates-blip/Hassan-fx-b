/* Public calendar client for GitHub Pages. No credentials or third-party iframe. */
(function(){
'use strict';
const endpoint='https://fx-broker-calendar-api.vercel.app/api/calendar/public';
const states=new WeakMap();
const forecastEndpoint='https://showmytrades.com/api/public/calendar/v1?impact=all&days=30&format=json';
const forecastSource='https://showmytrades.com/tools/economic-calendar';
const narwhalSource='https://narwhalapi.com/api/economic-calendar';
let narwhalCache={attempt:0,success:0,rows:[],status:'not checked'},narwhalPending=null;
async function loadNarwhal(){
 const now=Date.now();if(narwhalPending)return narwhalPending;if(now-narwhalCache.attempt<3600000)return narwhalCache;
 narwhalCache.attempt=now;narwhalPending=(async()=>{try{const res=await fetch('https://fx-broker-calendar-api.vercel.app/api/calendar/forecasts',{credentials:'omit',redirect:'error',signal:AbortSignal.timeout(15000)});if(!res.ok)throw Error('Unavailable');const data=await res.json(),stamp=Date.parse(data.generatedAt);if(data.schema!==1||!['success','partial'].includes(data.status)||!Number.isFinite(stamp)||stamp>now+60000||now-stamp>3660000||!Array.isArray(data.events)||data.events.length>2000)throw Error('Invalid forecast snapshot');const rows=data.events.filter(e=>valid(e)&&e.provider==='Narwhal'&&e.secondary===true&&e.forecast?.source===narwhalSource&&typeof e.forecast.value==='string'&&e.forecast.value.length<=100&&e.url===narwhalSource);narwhalCache={attempt:now,success:stamp,rows,status:data.retained===true?'retained (refresh unavailable)':'available'};}catch{narwhalCache={...narwhalCache,status:'unavailable'};}return narwhalCache;})().finally(()=>{narwhalPending=null});return narwhalPending;
}
let forecastCache={attempt:0,success:0,rows:[],status:'not checked'},forecastPending=null;
// Retain returned releases long enough for Yesterday in every supported timezone.
const recentReleaseWindowMs=48*3600000;
const forecastFreshnessMs=30*60000;
// The provider's clock is not the calendar payload generation time.
function forecastResponse(data,now){
 const generated=Date.parse(data?.generated_at),server=Number.isSafeInteger(data?.server_time)?data.server_time*1000:NaN;
 if(!Number.isFinite(generated)||!Number.isFinite(server)||Math.abs(server-now)>5*60000||generated>server+60000||server-generated>forecastFreshnessMs||now-generated>forecastFreshnessMs)throw Error('Stale or invalid forecast response');
 return {rows:forecastRows(data,now),generated};
}
const normalizedName=v=>v.normalize('NFKC').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
// Strict, currency-specific aliases; never match a different period, basis, stage or national EUR release.
const rateNames={USD:['fomc policy meeting final day','fed interest rate decision','federal funds rate'],GBP:['bank of england mpc announcement and minutes','boe interest rate decision','uk interest rate decision','official bank rate'],CAD:['bank of canada interest rate announcement','boc interest rate decision','canada interest rate decision','overnight rate'],AUD:['rba monetary policy decision','rba interest rate decision','australia interest rate decision','cash rate'],NZD:['rbnz monetary policy statement and ocr','rbnz interest rate decision','new zealand interest rate decision','official cash rate'],CHF:['snb monetary policy assessment','snb interest rate decision','swiss interest rate decision'],JPY:['bank of japan monetary policy meeting final day','boj interest rate decision','japan interest rate decision'],EUR:['ecb monetary policy meeting final day','ecb interest rate decision']};
function identity(e){
 const n=normalizedName(e.name);
 // ECB main refinancing and deposit facility are separate series; only exact names for EUR.
 if(e.currency!=='EUR'&&rateNames[e.currency]?.includes(n))return 'policy-rate';
 if(e.provider==='Narwhal'&&e.country==='CHE'&&e.currency==='CHF'&&n==='policy rate')return 'policy-rate';
 // Match only explicit measure and basis, at the same official release instant.
 const aliases={
  USD:{'cpi mom':'cpi-mom','consumer price index mom':'cpi-mom','cpi yoy':'cpi-yoy','consumer price index yoy':'cpi-yoy','core cpi mom':'core-cpi-mom','core consumer price index mom':'core-cpi-mom','core cpi yoy':'core-cpi-yoy','core consumer price index yoy':'core-cpi-yoy','pce price index mom':'pce-mom','pce price index month on month':'pce-mom','personal consumption expenditures price index mom':'pce-mom','pce price index yoy':'pce-yoy','pce price index year on year':'pce-yoy','core pce price index mom':'core-pce-mom','core pce price index month on month':'core-pce-mom','core pce price index yoy':'core-pce-yoy','core pce price index year on year':'core-pce-yoy','personal income mom':'income-mom','personal spending mom':'spending-mom'},
  GBP:{'consumer price index yoy':'cpi-yoy','cpi yoy':'cpi-yoy','consumer price index mom':'cpi-mom','cpi mom':'cpi-mom','core consumer price index yoy':'core-cpi-yoy','core cpi yoy':'core-cpi-yoy'}
 };
 const normalizedBasis=n.replace(/\b(?:january|february|march|april|may|june|july|august|september|october|november|december)\b/g,'').replace(/\s+/g,' ').trim().replace(/ month on month$/,' mom').replace(/ year on year$/,' yoy');
 if(aliases[e.currency]?.[normalizedBasis])return aliases[e.currency][normalizedBasis];
 if(e.currency==='USD'){
  if(/^(?:employment situation (?:january|february|march|april|may|june|july|august|september|october|november|december) nfp|nonfarm payrolls|non farm payrolls|nonfarm employment change|non farm employment change)$/.test(n))return 'nfp';
  if(/^(?:unemployment rate(?: (?:january|february|march|april|may|june|july|august|september|october|november|december))?)$/.test(n))return 'unemployment-rate';
 }
 return n;
}
function explicitMonth(e){return normalizedName(e.name).match(/\b(january|february|march|april|may|june|july|august|september|october|november|december)\b/)?.[1]??null;}
function sameEvent(a,b){const am=explicitMonth(a),bm=explicitMonth(b);if(am&&bm&&am!==bm)return false;const ap=a.reference||a.period,bp=b.reference||b.period;if(ap&&bp&&ap!==bp)return false;return a.currency===b.currency&&!!a.utc&&!!b.utc&&Date.parse(a.utc)===Date.parse(b.utc)&&(identity(a)===identity(b)||matchBlsUnadjusted(a,b)||matchBlsUnadjusted(b,a)||matchOnsMeasures(a,b)||matchOnsMeasures(b,a))&&!(a.currency==='EUR'&&a.provider!==b.provider&&(!a.country||!b.country||a.country!==b.country));}
function matchOnsMeasures(official,secondary){
 if(official.currency!=='GBP'||official.provider!=='ONS'||secondary.provider!=='Narwhal'||secondary.country!=='GBR')return false;
 const period=official.reference||official.period,other=secondary.reference||secondary.period;
 if(!period||period!==other)return false;
 const aliases={'uk-gdp-monthly-yoy':'gdp yoy','uk-gdp-3m3m':'gdp 3m 3m 3m','uk-industrial-production-mom':'industrial production mom','uk-construction-output-mom':'construction output mom'};
 return !!aliases[official.series_key]&&normalizedName(secondary.name)===aliases[official.series_key];
}
function matchBlsUnadjusted(official,secondary){
 if(official.currency!=='USD'||official.provider!=='BLS'||secondary.provider!=='Narwhal'||secondary.country!=='USA')return false;
 const period=official.reference||official.period,other=secondary.reference||secondary.period;
 if(!period||period!==other)return false;
 const n=normalizedName(secondary.name),metric=official.actual?.metric||official.previous?.metric||'';
 return (n==='cpi yoy nsa'&&identity(official)==='cpi-yoy'&&metric==='CPI-U all items, unadjusted annual change')||(n==='core cpi yoy nsa'&&identity(official)==='core-cpi-yoy'&&metric==='CPI-U less food and energy, unadjusted annual change');
}
// Coverage is measured only for known numeric releases; uncertain and qualitative events are separate.
function releaseApplicability(e){
 const n=normalizedName(e.name);
 if(/\b(?:holiday|speech|speaks|testimony|press conference|minutes|statement|panel discussion|remarks|hearing|forum|summit|report presentation)\b/.test(n)&&!(e.currency!=='EUR'&&rateNames[e.currency]?.includes(n)))return 'not_applicable';
 if(['actual','forecast','previous','revisedPrevious'].some(k=>numericValue(e[k])))return 'numeric';
 const id=identity(e);
 if(id==='policy-rate'||['nfp','unemployment-rate','cpi-mom','cpi-yoy','core-cpi-yoy','pce-mom','pce-yoy','core-pce-mom','core-pce-yoy','income-mom','spending-mom'].includes(id))return 'numeric';
 if(/\b(?:interest rate decision|deposit facility rate|cash rate target|overnight rate target|unemployment rate|jobless claims|nonfarm payrolls|non farm payrolls|manufacturing pmi|services pmi|composite pmi|consumer confidence index|retail sales volume|trade balance|average hourly earnings)\b/.test(n)||/\b(?:mom|yoy|qoq|month on month|year on year|quarter on quarter|annualized)\b/.test(n))return 'numeric';
 return 'unknown';
}
function coverage(rows,now){
 const out={total:rows.length,eligible:0,withForecast:0,upcoming:0,upcomingForecast:0,released:0,actual:0,previous:0,missing:[],excluded:{cancelled:0,unconfirmed:0,not_applicable:0,unknown:0},reasons:{actual:{},forecast:{},previous:{}}};
 const add=(field,reason)=>{const o=out.reasons[field];o[reason]=(o[reason]||0)+1;};
 for(const e of rows){
  const stamp=Date.parse(e.utc||'');let reason=e.cancelled?'cancelled':e.scheduleUnconfirmed||!Number.isFinite(stamp)?'unconfirmed':null;
  if(!reason){const kind=releaseApplicability(e);if(kind!=='numeric')reason=kind;}
  if(reason){out.excluded[reason]++;for(const field of ['actual','forecast','previous'])add(field,reason);continue;}
  out.eligible++;
  const upcoming=stamp>now,actual=hasRecordedNumericValue(e,e.actual),forecast=!!numericValue(e.forecast)&&!e.forecastConflict,previous=hasRecordedNumericValue(e,e.previous);
  if(forecast)out.withForecast++;if(previous)out.previous++;
  add('forecast',e.forecastConflict?'conflicting_sources':forecast?'present':'provider_missing');
  add('previous',previous?'present':'source_missing');
  if(upcoming){out.upcoming++;if(forecast)out.upcomingForecast++;else out.missing.push({currency:e.currency,name:e.name,utc:e.utc});add('actual','upcoming');}
  else{out.released++;if(actual)out.actual++;add('actual',actual?'present':'awaiting_result');}
 }
 return out;
}
function forecastRows(data,now){
 if(!data||!Array.isArray(data.events)||data.events.length>5000)throw Error('Invalid forecast response');
 const seen=new Set(),out=[];
 const value=v=>typeof v==='string'&&v.trim()&&v.length<=100?{value:v.trim(),source:forecastSource}:undefined;
 for(const r of data.events){
  if(!r||typeof r.id!=='string'||r.id.length>240||seen.has(r.id)||typeof r.title!=='string'||!r.title.trim()||r.title.length>240||!Object.values(countryMap).includes(r.currency)||!Number.isSafeInteger(r.ts)||typeof r.time!=='string'||Date.parse(r.time)!==r.ts*1000||!['high','medium','low'].includes(r.impact)||!['scheduled','moved','tentative'].includes(r.status))continue;
  const t=r.ts*1000;if(t<now-recentReleaseWindowMs||t>now+30*86400000+60000)continue;
  seen.add(r.id);const utc=new Date(t).toISOString(),uncertain=r.status==='tentative'||!['official','sources_agree'].includes(r.confidence);
  const forecast=value(r.forecast),updated=typeof r.forecast_updated_at==='string'?Date.parse(r.forecast_updated_at):NaN;
  if(forecast&&Number.isFinite(updated)&&updated<=Math.min(now,t)+60000)forecast.updatedAt=new Date(updated).toISOString();
  out.push({id:r.id,date:utc.slice(0,10),utc,currency:r.currency,name:r.title.trim(),impact:r.impact[0].toUpperCase()+r.impact.slice(1),provider:'ShowMyTrades',url:forecastSource,period:typeof r.period==='string'&&/^\d{4}-\d{2}$/.test(r.period)?r.period:undefined,confidence:r.confidence,providerStatus:r.status,forecast,previous:value(r.previous),actual:t<=now&&!uncertain?value(r.actual):undefined,scheduleUnconfirmed:uncertain,secondary:true});
 }
 if(!out.length&&data.events.length)throw Error('No valid forecast entries');
 return out;
}
async function loadForecast(){
 const now=Date.now();if(forecastPending)return forecastPending;
 if(now-forecastCache.attempt<(forecastCache.status==='unavailable'?60000:900000))return forecastCache;
 forecastCache.attempt=now;
 forecastPending=(async()=>{try{
  const res=await fetch(forecastEndpoint,{credentials:'omit',signal:AbortSignal.timeout(12000),cache:'no-store',redirect:'error',referrerPolicy:'no-referrer'});
  if(!res.ok)throw Error('Forecast unavailable');
  const raw=await res.text();if(raw.length>3000000)throw Error('Forecast response too large');
  const {rows,generated}=forecastResponse(JSON.parse(raw),Date.now());
  forecastCache={attempt:now,success:Math.min(Date.now(),generated),rows,status:'available'};
 }catch{forecastCache={...forecastCache,status:'unavailable'}}return forecastCache})().finally(()=>{forecastPending=null});
 return forecastPending;
}
function mergeForecast(official,secondary,now){
 // Accept a list of authorized provider snapshots, in configured priority order.
 const sources=Array.isArray(secondary)?secondary:[secondary];
 let combined=official;
 for(const source of sources)combined=mergeOneForecast(combined,source,now);
 return combined;
}
function mergeOneForecast(official,secondary,now){
 if(!secondary.success||now-secondary.success>(secondary.rows?.some(e=>e.provider==='Narwhal')?3660000:1800000))return official;
 const rows=official.map(e=>({...e})),seen=new Set();
 for(const e of secondary.rows){
  if(Date.parse(e.utc)<now-recentReleaseWindowMs||seen.has(e.id))continue;seen.add(e.id);
  const matches=rows.filter(o=>sameEvent(o,e));
  if(matches.length===1){const o=matches[0];if(!o.cancelled&&(!e.scheduleUnconfirmed||(!o.secondary&&!o.scheduleUnconfirmed&&e.confidence==='single_source'&&e.providerStatus==='scheduled'))){if(o.forecast&&e.forecast&&o.forecast.source!==e.forecast.source&&o.forecast.value!==e.forecast.value)o.forecastConflict=true;o.forecast=o.forecast||e.forecast;if(!e.scheduleUnconfirmed){o.previous=o.previous||e.previous;if(!o.actual&&e.actual)o.actual=e.actual;}}continue}
  if(matches.length||rows.some(o=>o.secondary&&o.currency===e.currency&&o.utc===e.utc&&normalizedName(o.name)===normalizedName(e.name)))continue;
  rows.push(e);
 }
 return rows;
}
const countryMap={us:'USD',eu:'EUR',gb:'GBP',jp:'JPY',au:'AUD',ca:'CAD',ch:'CHF',nz:'NZD',cn:'CNY'};
const countries={USD:'United States',EUR:'Euro area',GBP:'United Kingdom',JPY:'Japan',AUD:'Australia',CAD:'Canada',CHF:'Switzerland',NZD:'New Zealand',CNY:'China'};
const shortName=e=>e.name.replace(/^FOMC policy meeting — final day$/,'Fed Interest Rate Decision').replace(/^RBNZ monetary policy statement and OCR$/,'New Zealand Interest Rate Decision').replace(/^SNB monetary policy assessment$/,'Swiss Interest Rate Decision').replace(/^RBA monetary policy decision$/,'Australia Interest Rate Decision').replace(/^Bank of Canada interest rate announcement$/,'Canada Interest Rate Decision').replace(/^Bank of England MPC announcement and minutes$/,'UK Interest Rate Decision').replace(/^ECB monetary policy meeting — final day$/,'ECB Interest Rate Decision').replace(/^CPI — /,'Inflation (CPI) — ').replace(/^PPI — /,'Producer Prices (PPI) — ').replace(/^Industrial producer price index — /,'Producer Prices (PPI) — ');
const prefsKey='fx-native-calendar-preferences-v1';
const readPrefs=()=>{try{return JSON.parse(localStorage.getItem(prefsKey)||'{}')}catch{return {}}};
const localZone=()=>{try{return Intl.DateTimeFormat().resolvedOptions().timeZone||'UTC'}catch{return 'UTC'}};
const zones=[['Asia/Kuala_Lumpur','Malaysia (MYT)'],['Asia/Karachi','Pakistan (PKT)'],['UTC','UTC'],['America/New_York','New York'],['Europe/London','London']];
const make=(tag,text)=>{const e=document.createElement(tag);if(text!==undefined)e.textContent=text;return e};
const dateKey=(d,zone)=>new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d).filter(p=>['year','month','day'].includes(p.type)).sort((a,b)=>['year','month','day'].indexOf(a.type)-['year','month','day'].indexOf(b.type)).map(p=>p.value).join('-');
const shift=(d,n)=>new Date(Date.parse(d+'T00:00:00Z')+n*86400000).toISOString().slice(0,10);
function range(rows,mode,zone,now,from,to){
 const today=dateKey(now,zone),monday=shift(today,-((new Date(today+'T00:00:00Z').getUTCDay()+6)%7));
 const bounds=mode==='custom'?(from&&to&&from<=to?[from,to]:['9999-12-31','0001-01-01']):mode==='yesterday'?[shift(today,-1),shift(today,-1)]:mode==='forward'?[today,'9999-12-31']:mode==='today'?[today,today]:mode==='tomorrow'?[shift(today,1),shift(today,1)]:mode==='week'?[monday,shift(monday,6)]:mode==='last-week'?[shift(monday,-7),shift(monday,-1)]:mode==='next-week'?[shift(monday,7),shift(monday,13)]:null;
 return rows.filter(e=>{const d=e.utc?dateKey(new Date(e.utc),zone):e.date;return !bounds||d>=bounds[0]&&d<=bounds[1]});
}
function releaseState(e,now){if(e.cancelled||e.scheduleStatus==='cancelled')return 'Cancelled';if(e.scheduleStatus==='postponed'||e.scheduleStatus==='delayed')return 'Delayed';if(e.scheduleStatus==='tentative'||e.providerStatus==='tentative')return 'Tentative';if(e.scheduleStatus==='all_day')return e.actual?'Released':'All Day';if(e.scheduleUnconfirmed)return 'Time unconfirmed';if(!e.utc)return 'Time pending';if(Date.parse(e.utc)>now)return 'Upcoming';return e.actual?'Released':'Awaiting result';}
function valid(e){return e&&/^\d{4}-\d{2}-\d{2}$/.test(e.date)&&Number.isFinite(Date.parse(e.date))&&(!e.utc||Number.isFinite(Date.parse(e.utc)))&&Object.values(countryMap).includes(e.currency)&&['High','Medium','Low'].includes(e.impact)&&typeof e.name==='string'&&typeof e.provider==='string'}
function link(url,label){try{const u=new URL(url);if(u.protocol==='https:'){const a=make('a',label);a.href=u.href;a.target='_blank';a.rel='noopener noreferrer';return a}}catch{}return make('span',label)}
function valueLink(v){const el=v.source===forecastSource||v.source===narwhalSource?make('span',v.value):link(v.source,v.value);if(v.updatedAt)el.title='Forecast last updated: '+v.updatedAt;return el;}
function numericValue(v){const m=String(v?.value??'').trim().match(/^([+-]?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+))\s*(%|K|M|B|T)?$/i);if(!m)return null;const n=Number(m[1].replace(/,/g,''));return Number.isFinite(n)?{n,unit:(m[2]||'').toUpperCase()}:null;}
// Official Fed target ranges are valid released observations, not scalar values.
function hasRecordedNumericValue(e,v){
 if(numericValue(v))return true;
 if(e.provider!=='Federal Reserve'||e.currency!=='USD'||v?.metric!=='Federal funds target range')return false;
 const m=/^([+-]?\d+(?:\.\d+)?)\s*[–-]\s*([+-]?\d+(?:\.\d+)?)%$/.exec(String(v.value||''));
 return !!m&&Number.isFinite(Number(m[1]))&&Number.isFinite(Number(m[2]))&&Number(m[1])<=Number(m[2]);
}
function surprise(e){if(!e.actual||!e.forecast||e.forecastConflict)return null;const a=numericValue(e.actual),f=numericValue(e.forecast);if(!a||!f||a.unit!==f.unit||a.n===f.n)return null;return a.n>f.n?'above':'below';}
function addValue(tr,v,note){const td=make('td');td.append(v&&typeof v.value==='string'?valueLink(v):make('span','—'));if(note)td.append(make('small',note));tr.append(td)}

const historyUrl=typeof document!=='undefined'&&document.currentScript?.src?new URL('calendar-history.json',document.currentScript.src).href:null;
let historyPending=null,historyCache=null,historyAttempt=0;
function archiveRetryMs(cache){return cache?.source==='database'&&!cache.cached?15*60000:60000;}
function chooseArchiveSnapshot(cache,incoming){
 if(!incoming)return cache?{...cache,cached:true}:null;
 if(cache&&incoming.rows.length<cache.rows.length)return {...cache,cached:true};
 return {...incoming,cached:false};
}
const archiveRemote='https://raw.githubusercontent.com/fxbrokerupdates-blip/Hassan-fx-b/calendar-official-archive-data/pages/calendar-history.json';
async function readArchive(url){
 const r=await fetch(url,{credentials:'omit',redirect:'error',signal:AbortSignal.timeout(5000)});if(!r.ok)throw Error('History unavailable');
 const raw=await r.text();if(raw.length>12000000)throw Error('History exceeds limit');const d=JSON.parse(raw);
 if(d?.schema!==1||d.mode!=='dated-official-archive-snapshot'||!Array.isArray(d.rows)||d.rows.length<275||d.rows.length>25000||!/^\d{4}-\d{2}-\d{2}$/.test(d.asOf)||Date.parse(d.asOf)>Date.now())throw Error('Invalid archive');
 return d;
}
const archiveDatabase='https://uunqgrxixpbahftmdigc.supabase.co/rest/v1/fx_calendar_official_archive';
// This publishable key already serves the official BLS/BOC mirrors. It cannot write archive rows.
const archivePublicKey='sb_publishable_u8FSxspJY4yyL0swCOpj0g_uL0xXpNe';
async function readDatabaseArchive(fetcher=fetch,now=Date.now()){
 const rows=[],signal=AbortSignal.timeout(8000);let last=0;
 const fields='archive_id,provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url';
 for(let page=0;page<26;page++){
  const url=archiveDatabase+'?select='+fields+'&order=archive_id.asc&archive_id=gt.'+last+'&limit=1000';
  const res=await fetcher(url,{credentials:'omit',redirect:'error',signal,headers:{apikey:archivePublicKey,Accept:'application/json'}});
  if(!res.ok)throw Error('Archive database unavailable');
  const raw=await res.text();if(raw.length>1500000)throw Error('Archive page too large');
  const batch=JSON.parse(raw);if(!Array.isArray(batch)||batch.length>1000)throw Error('Invalid archive page');
  for(const r of batch){
   if(!Number.isSafeInteger(r.archive_id)||r.archive_id<=last||historySources[r.provider]?.[0]!==r.currency||typeof r.source_url!=='string'||!r.source_url.startsWith('https://'+historySources[r.provider][1]+'/')||!['actual','previous','revised_previous'].includes(r.value_kind)||!Number.isFinite(Date.parse(r.released_at))||Date.parse(r.released_at)>now||!Number.isFinite(Date.parse(r.observed_at))||Date.parse(r.observed_at)<Date.parse(r.released_at)||Date.parse(r.observed_at)>now+60000)throw Error('Invalid archive observation');
   last=r.archive_id;const {archive_id,...row}=r;rows.push(row);
   if(rows.length>25000)throw Error('Archive exceeds limit');
  }
  if(batch.length<1000){
   if(rows.length<275)throw Error('Incomplete database archive');
   return {schema:1,mode:'dated-official-archive-snapshot',asOf:new Date(now).toISOString().slice(0,10),source:'database',rows};
  }
 }
 throw Error('Archive pagination incomplete');
}
function loadArchive(){
 if(historyPending)return historyPending;
 if(historyAttempt&&Date.now()-historyAttempt<archiveRetryMs(historyCache))return Promise.resolve(historyCache);
 historyAttempt=Date.now();
 historyPending=(async()=>{let d;const production=typeof location!=='undefined'&&['forexbrokerupdates.com','www.forexbrokerupdates.com'].includes(location.hostname);
 if(production){try{d=await readDatabaseArchive()}catch{}}
 if(!d){
  const remote=production?readArchive(archiveRemote).then(x=>({...x,source:'github'})).catch(()=>null):Promise.resolve(null);
  const local=historyUrl?readArchive(historyUrl).then(x=>({...x,source:'static'})).catch(()=>null):Promise.resolve(null);
  const [latest,fallback]=await Promise.all([remote,local]);
  d=latest&&(!fallback||latest.rows.length>=fallback.rows.length)?latest:fallback;
 }
 // Never replace a larger validated archive with a smaller fallback or lagging database.
 historyCache=chooseArchiveSnapshot(historyCache,d);
 return historyCache;
 })().finally(()=>{historyPending=null;});return historyPending;
}
// Reconcile only source-proven BEA prior-period vintages; keep all stored observations intact.
function reconcileBeaPrevious(rows){
 const eligible=r=>r?.provider==='BEA'&&r.currency==='USD'&&r.release_stage==='initial'&&typeof r.series_key==='string'&&typeof r.metric==='string'&&/^\d{4}-(0[1-9]|1[0-2])$/.test(r.reference_period)&&/^https:\/\/www\.bea\.gov\/news\/\d{4}\/personal-income-and-outlays-[a-z]+-\d{4}$/.test(r.source_url)&&Number.isFinite(Date.parse(r.released_at))&&/^[+-]?\d+(?:\.\d+)?%$/.test(r.value_text);
 const key=r=>JSON.stringify([r.series_key,r.metric,r.reference_period]);
 const groups=new Map();
 for(const r of rows){if(!eligible(r))continue;const k=key(r);if(!groups.has(k))groups.set(k,[]);groups.get(k).push(r);}
 const excluded=new Set();
 for(const group of groups.values()){
  const originals=group.filter(r=>r.value_kind==='actual');
  if(originals.length!==1)continue;
  const current=originals[0],same=r=>r.released_at===current.released_at;
  const priorValues=group.filter(r=>r.value_kind==='previous'&&same(r));
  const revisions=group.filter(r=>r.value_kind==='revised_previous'&&same(r));
  if(priorValues.length!==2||revisions.length!==1)continue;
  const revised=revisions[0];if(revised.source_url!==current.source_url)continue;
  const redundant=priorValues.find(r=>r.value_text===revised.value_text&&r.source_url===revised.source_url);
  const original=priorValues.find(r=>r.value_text!==revised.value_text&&r.source_url!==revised.source_url);
  if(!redundant||!original)continue;
  const [year,month]=current.reference_period.split('-').map(Number),priorPeriod=new Date(Date.UTC(year,month-2,1)).toISOString().slice(0,7);
  const evidence=(groups.get(JSON.stringify([current.series_key,current.metric,priorPeriod]))||[]).filter(r=>r.value_kind==='actual'&&Date.parse(r.released_at)<Date.parse(current.released_at));
  if(evidence.length===1&&evidence[0].source_url===original.source_url&&evidence[0].value_text===original.value_text)excluded.add(redundant);
 }
 return rows.filter(r=>!excluded.has(r));
}
function retainedCalendarRows(data,live,now){
 if(!data||!Array.isArray(data.rows)||data.rows.length>25000)return live;
 const groups=new Map();
 for(const r of reconcileBeaPrevious(data.rows)){
  if(!r||historySources[r.provider]?.[0]!==r.currency||typeof r.metric!=='string'||typeof r.series_key!=='string'||!['actual','previous','revised_previous'].includes(r.value_kind)||typeof r.value_text!=='string'||!/^[+-]?\d+(?:\.\d+)?%(?: annualized)?$/.test(r.value_text)||typeof r.source_url!=='string'||!r.source_url.startsWith('https://'+historySources[r.provider][1]+'/')||!/^\d{4}(?:-(?:\d{2}(?:-\d{2})?|Q[1-4]))?$/.test(r.reference_period)||!['initial','advance','second','third','revised','decision','final'].includes(r.release_stage))continue;
  const stamp=Date.parse(r.released_at);if(!Number.isFinite(stamp)||stamp>=now-48*3600000)continue;
  const utc=new Date(stamp).toISOString(),key=[r.provider,r.currency,r.series_key,r.reference_period,r.release_stage,utc].join('|');
  if(!groups.has(key))groups.set(key,{provider:r.provider,currency:r.currency,date:utc.slice(0,10),utc,name:r.metric+' — '+r.reference_period+(r.release_stage==='initial'?'':' ('+r.release_stage+')'),url:r.source_url,impact:'Unrated',archived:true,reference:r.reference_period,metric:r.metric,conflicts:new Set()});
  const row=groups.get(key),field=r.value_kind==='revised_previous'?'revisedPrevious':r.value_kind;
  if(row[field]&&row[field].value!==r.value_text){row.conflicts.add(field);delete row[field];}
  if(!row.conflicts.has(field)&&!row[field])row[field]={value:r.value_text,source:r.source_url,metric:r.metric};
 }
 const out=live.map(e=>({...e})),liveIndex=new Map();
 const keyFor=(e,metric)=>[e.provider,e.currency,Date.parse(e.utc),metric].join('|');
 for(const e of out){
  if(e.secondary||e.cancelled||e.scheduleUnconfirmed)continue;
  const metric=e.actual?.metric||e.previous?.metric;if(!metric)continue;
  const k=keyFor(e,metric);if(!liveIndex.has(k))liveIndex.set(k,[]);liveIndex.get(k).push(e);
 }
 for(const row of groups.values()){
  if(!row.actual)continue;
  const matches=(liveIndex.get(keyFor(row,row.metric))||[]).filter(e=>!(e.reference||e.period)||(e.reference||e.period)===row.reference);
  const exact=matches.filter(e=>(e.reference||e.period)===row.reference);
  if(exact.length===1&&matches.length===1){
   const target=exact[0];
   // Restore only missing values from the same publisher, timestamp, metric and reference.
   // Never replace a live release value or an explicitly conflicting observation.
   if(!target.actual)target.actual=row.actual;
   if(!target.previous&&row.previous)target.previous=row.previous;
   if(!target.revisedPrevious&&row.revisedPrevious)target.revisedPrevious=row.revisedPrevious;
   continue;
  }
  if(matches.some(e=>e.actual))continue;
  // Ambiguous or incomplete live identity: retain the independently dated archival row.
  const {conflicts,metric,...pub}=row;out.push(pub);
 }
 return out;
}
const historySources={'Australian Bureau of Statistics':['AUD','www.abs.gov.au'],'National Bureau of Statistics of China':['CNY','www.stats.gov.cn'],'BLS':['USD','www.bls.gov'],'BEA':['USD','www.bea.gov'],'ONS':['GBP','www.ons.gov.uk'],'Eurostat':['EUR','ec.europa.eu'],'Reserve Bank of Australia':['AUD','www.rba.gov.au'],'Bank of Canada':['CAD','www.bankofcanada.ca'],'Stats NZ':['NZD','www.stats.govt.nz'],'Statistics Bureau of Japan':['JPY','www.stat.go.jp'],'Swiss Federal Statistical Office':['CHF','www.bfs.admin.ch']};

const regionalHistoryCredits={'Stats NZ':['This work is based on/includes Stats NZ’s data which are licensed by Stats NZ for reuse under the Creative Commons Attribution 4.0 International licence.','https://www.stats.govt.nz/about-us/copyright/'],'Statistics Bureau of Japan':['Source: Statistics Bureau, Ministry of Internal Affairs and Communications, Japan (data adapted).','https://www.stat.go.jp/english/info/riyou.htm'],'Swiss Federal Statistical Office':['Source: Swiss Federal Statistical Office (FSO), Swiss Consumer Price Index; data adapted.','https://www.bfs.admin.ch/en/terms-of-use']};
function historyCredit(provider){const c=regionalHistoryCredits[provider];if(!c)return null;const el=make('small',c[0]+' ');el.append(link(c[1],'Reuse terms'));return el;}
function historyRows(data,e,now=Date.now()){
 if(data?.schema!==1||data.mode!=='dated-official-archive-snapshot'||!Array.isArray(data.rows)||data.rows.length>25000||!/^\d{4}-\d{2}-\d{2}$/.test(data.asOf)||Date.parse(data.asOf)>now)return [];
 if(e.secondary||e.cancelled||historySources[e.provider]?.[0]!==e.currency)return [];
 const rows=data.rows.filter(r=>r&&r.provider===e.provider&&r.currency===e.currency&&typeof r.metric==='string'&&typeof r.series_key==='string'&&['actual','previous','revised_previous'].includes(r.value_kind)&&typeof r.value_text==='string'&&/^[+-]?\d+(?:\.\d+)?%(?: annualized)?$/.test(r.value_text)&&Number.isFinite(Date.parse(r.released_at))&&Date.parse(r.released_at)<=now&&/^\d{4}(?:-(?:\d{2}(?:-\d{2})?|Q[1-4]))?$/.test(r.reference_period)&&['initial','advance','second','third','revised','decision','final'].includes(r.release_stage)&&typeof r.source_url==='string'&&r.source_url.startsWith('https://'+historySources[e.provider][1]+'/'));
 let metric=e.actual?.metric||e.previous?.metric;
 if(!metric&&e.provider==='Reserve Bank of Australia'&&e.name==='RBA monetary policy decision')metric='Cash rate target';
 if(!metric&&e.provider==='Bank of Canada'&&e.name==='Bank of Canada interest rate announcement')metric='Announced target for overnight rate';
 if(!metric&&e.provider==='BEA'&&/^GDP — Q[1-4] (advance|second|third) estimate$/.test(e.name))metric='Real GDP, seasonally adjusted annual rate';
 if(!metric)return [];
 const exact=reconcileBeaPrevious(rows.filter(r=>r.metric===metric)),keys=new Set(exact.map(r=>r.series_key));if(keys.size!==1)return [];
 const byRelease=new Map(),conflicts=new Set();
 for(const r of exact){
  const id=[r.released_at,r.reference_period,r.release_stage].join('|');
  if(!byRelease.has(id))byRelease.set(id,{time:r.released_at,period:r.reference_period,stage:r.release_stage,metric:r.metric});
  const item=byRelease.get(id),field=r.value_kind;
  if(item[field]&&item[field].value!==r.value_text){conflicts.add(id+'|'+field);delete item[field];}
  if(!conflicts.has(id+'|'+field)&&!item[field])item[field]={value:r.value_text,source:r.source_url};
 }
 return [...byRelease.values()].filter(r=>r.actual||r.previous||r.revised_previous).sort((a,b)=>a.time.localeCompare(b.time)||a.stage.localeCompare(b.stage)).slice(-60);
}
function historyChart(rows){
 const points=rows.map((r,i)=>({i,n:r.actual?Number(r.actual.value.replace(/%.*/,'')):null})).filter(p=>p.n!==null&&Number.isFinite(p.n));
 if(points.length<2)return null;
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg'),el=(tag,attrs)=>{const a=document.createElementNS(ns,tag);for(const [k,v] of Object.entries(attrs))a.setAttribute(k,String(v));svg.append(a);return a;};
 svg.setAttribute('viewBox','0 0 420 154');svg.setAttribute('role','img');svg.setAttribute('aria-label','Historical actual releases in chronological publication order');svg.classList.add('fx-ec-history-chart');
 const vals=points.map(p=>p.n),lo=Math.min(...vals),hi=Math.max(...vals),pad=Math.max((hi-lo)*.12,.05),min=lo-pad,max=hi+pad,x=i=>38+i*370/Math.max(1,rows.length-1),y=n=>12+(max-n)*108/(max-min);
 for(let j=0;j<3;j++){const n=max-(max-min)*j/2;el('line',{x1:38,y1:y(n),x2:408,y2:y(n),stroke:'currentColor','stroke-opacity':.16});const t=el('text',{x:34,y:y(n)+3,'text-anchor':'end','font-size':9,fill:'currentColor'});t.textContent=Number(n.toFixed(2))+'%';}
 for(let i=1;i<points.length;i++)if(points[i].i===points[i-1].i+1)el('line',{x1:x(points[i-1].i),y1:y(points[i-1].n),x2:x(points[i].i),y2:y(points[i].n),stroke:'#b38a49','stroke-width':2});
 for(const p of points){const dot=el('circle',{cx:x(p.i),cy:y(p.n),r:3,fill:'#b38a49'}),tip=document.createElementNS(ns,'title');tip.textContent=rows[p.i].period+' · '+rows[p.i].actual.value;dot.append(tip);}
 for(const [i,anchor] of [[0,'start'],[rows.length-1,'end']]){const t=el('text',{x:x(i),y:144,'text-anchor':anchor,'font-size':10,fill:'currentColor'});t.textContent=rows[i].time.slice(0,10);}
 return svg;
}
async function renderHistory(section,e,zone){
 try{
  if(!historyUrl||!historySources[e.provider]||e.secondary){section.textContent='Official history is not available for this event.';return;}
  const data=await loadArchive(),rows=historyRows(data,e);if(!section.isConnected)return;
  section.replaceChildren(make('h3','Release history'));
  if(!rows.length){section.append(make('p','No verified history for this exact measure in the current archive.'));return;}
  section.append(make('p',rows[0].metric+' · Official archive snapshot '+data.asOf+' · Publication vintages, not a continuous live series.'));const regionalCredit=historyCredit(e.provider);if(regionalCredit)section.append(regionalCredit);
  const chart=historyChart(rows);if(chart)section.append(chart);
  const sc=make('div');sc.className='fx-ec-history-scroll';const table=make('table'),head=make('thead'),tr=make('tr');for(const h of ['Released','Period / stage','Actual','Forecast','Previous','Revised'])tr.append(make('th',h));head.append(tr);table.append(head);const body=make('tbody');
  for(const r of [...rows].reverse()){const row=make('tr');row.append(make('td',dateKey(new Date(r.time),zone)),make('td',r.period+' · '+r.stage));for(const k of ['actual','forecast','previous','revised_previous']){const cell=make('td');cell.append(r[k]?valueLink(r[k]):make('span','—'));row.append(cell);}body.append(row);}table.append(body);sc.append(table);section.append(sc);
  section.append(make('p','Historical forecast unavailable in this official snapshot. Blank values are not zero. '+(e.provider==='Reserve Bank of Australia'?'Source: Reserve Bank of Australia '+[...new Set(rows.map(r=>r.time.slice(0,4)))].join(', ')+'. RBA data are available free from the RBA; no endorsement implied.':e.provider==='Australian Bureau of Statistics'?'Source: Australian Bureau of Statistics (adapted; CC BY 4.0).':e.provider==='National Bureau of Statistics of China'?'Quoted from the website of the National Bureau of Statistics: www.stats.gov.cn.':e.provider==='ONS'?'Source: Office for National Statistics, Open Government Licence v3.0 (adapted).':'Source: '+e.provider+' (adapted from official publications; no endorsement implied).')));
 }catch{if(section.isConnected)section.textContent='Official history could not be loaded. Please reopen this event.';}
}


// ONS first-party economic releases are an explicitly reusable, attributed subset.
// Never export consensus values, merged third-party fields, or unknown licensing.
const exportCredit='ONS: Adapted from data from the Office for National Statistics licensed under the Open Government Licence v.3.0';
const exportLicense='https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/';
function officialExportUrl(url){
 try{const u=new URL(url);return u.origin==='https://www.ons.gov.uk'&&!u.search&&!u.hash&&!u.username&&!u.password&&(/^\/releases\/[a-z0-9-]+$/i.test(u.pathname)||/^\/(?:economy|businessindustryandtrade)\/[a-z0-9/]+\/bulletins\/[a-z0-9/]+$/i.test(u.pathname))?u.href:null;}catch{return null;}
}
function exportRows(rows){
 const out=[],seen=new Set();
 for(const e of rows){
  const source=officialExportUrl(e.url);
  if(e.provider!=='ONS'||e.currency!=='GBP'||e.secondary||e.cancelled||e.scheduleUnconfirmed||!source||typeof e.name!=='string'||!Number.isFinite(Date.parse(e.utc)))continue;
  if(e.attribution!==exportCredit&&!(e.scheduleStatus==='scheduled'&&source.includes('/releases/')))continue;
  const row={event:e.name,currency:'GBP',utc:new Date(e.utc).toISOString(),reference:e.reference||e.period||'',series:e.series_key||'',stage:e.release_stage||'',source,attribution:exportCredit,license:exportLicense};
  // Only individually source-linked ONS data from explicitly attributed bulletin rows.
  if(e.attribution===exportCredit)for(const key of ['actual','previous','revisedPrevious']){
   const v=e[key],url=officialExportUrl(v?.source);
   if(url&&url.includes('/bulletins/')&&numericValue(v)){row[key]=v.value;row[key+'Source']=url;}
  }
  const id=JSON.stringify([row.utc,row.series||row.event,row.reference,row.stage]);
  if(!seen.has(id)){seen.add(id);out.push(row);}
 }
 return out;
}
function calendarExport(rows,format,now){
 const data=exportRows(rows);
 if(format==='json')return JSON.stringify({schema:1,scope:'ONS first-party economic releases only; consensus excluded',attribution:exportCredit,license:exportLicense,events:data},null,2);
 if(format==='csv'){
  const fields=['event','currency','utc','reference','series','stage','actual','actualSource','previous','previousSource','revisedPrevious','revisedPreviousSource','source','attribution','license'];
  const csv=v=>{let s=String(v??'');if(/^\s*[=+@\-\t\r]/.test(s)&&!numericValue({value:s}))s="'"+s;return '"'+s.replace(/"/g,'""')+'"';};
  return [fields.join(','),...data.map(row=>fields.map(k=>csv(row[k])).join(','))].join('\r\n')+'\r\n';
 }
 if(format==='ics'){
  const esc=v=>String(v).replace(/\\/g,'\\\\').replace(/\r\n|\r|\n/g,'\\n').replace(/;/g,'\\;').replace(/,/g,'\\,');
  const stamp=v=>new Date(v).toISOString().replace(/[-:]/g,'').replace(/\.\d{3}/,'');
  const fold=line=>{const chunks=[];let chunk='',size=0;for(const char of line){const n=new TextEncoder().encode(char).length;if(size+n>75){chunks.push(chunk);chunk=' ';size=1;}chunk+=char;size+=n;}chunks.push(chunk);return chunks.join('\r\n');};
  const lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//FX Broker Updates//Official ONS releases//EN','CALSCALE:GREGORIAN'];
  for(const row of data){const uid=encodeURIComponent([row.utc,row.series||row.event,row.reference,row.stage].join('|'))+'@forexbrokerupdates.com';lines.push('BEGIN:VEVENT','UID:'+uid,'DTSTAMP:'+stamp(now),'DTSTART:'+stamp(row.utc),'SUMMARY:'+esc(row.event+' (GBP)'),'DESCRIPTION:'+esc(row.attribution+' | '+row.license),'URL:'+row.source,'END:VEVENT');}
  lines.push('END:VCALENDAR');return lines.map(fold).join('\r\n')+'\r\n';
 }
 throw Error('Unsupported export');
}
function downloadOfficialExport(rows,format){
 const data=calendarExport(rows,format,Date.now()),mime={csv:'text/csv',json:'application/json',ics:'text/calendar'}[format],url=URL.createObjectURL(new Blob([data],{type:mime+';charset=utf-8'})),a=make('a');
 a.href=url;a.download='fxbu-official-ons-calendar.'+format;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);
}


function reminderKey(e){return JSON.stringify([e.provider,e.currency,e.name,e.reference||e.period||'',e.utc]);}
function canRemind(e,now){return !e.secondary&&!e.cancelled&&!e.scheduleUnconfirmed&&Number.isFinite(Date.parse(e.utc))&&releaseState(e,now)==='Upcoming';}
function reminderMessages(reminders,rows,now){
 const messages=[];
 for(const [key,r] of reminders){
  const match=rows.find(e=>reminderKey(e)===key);
  // A cancellation or a changed schedule cannot trigger an obsolete reminder.
  if(!match||match.cancelled||match.scheduleUnconfirmed||['Tentative','Delayed'].includes(releaseState(match,now))){
   reminders.delete(key);messages.push(r.name+' — schedule no longer confirmed. Reminder cancelled.');continue;
  }
  if(now>=r.due){reminders.delete(key);messages.push(r.name+' — scheduled release time reached. Check Actual when published.');}
 }
 return messages;
}

// Measure observed transitions only; an old result loaded at page open is not a latency sample.
function actualObservationKey(e){return JSON.stringify([e.provider,e.currency,e.country||'',e.series_key||e.name,e.reference||e.period||'',e.release_stage||'',e.utc]);}
function observeActualTransitions(before,after,assembledAt,renderedAt){
 const old=new Map(before.map(e=>[actualObservationKey(e),e])),api=Date.parse(assembledAt),render=Date.parse(renderedAt),samples=[];
 if(!Number.isFinite(api)||!Number.isFinite(render)||render<api)return samples;
 for(const e of after){
  const previous=old.get(actualObservationKey(e)),published=Date.parse(e.publishedAt);
  if(!previous||previous.actual||!e.actual||e.secondary||e.cancelled||e.scheduleUnconfirmed||!e.publicationTimeSource||e.actual.source!==e.publicationTimeSource||!Number.isFinite(published)||api<published)continue;
  samples.push({key:actualObservationKey(e),publisherReportedAt:e.publishedAt,apiAssembledAt:assembledAt,browserObservedAt:renderedAt,publicationToApiObservedMs:api-published,publicationToBrowserObservedMs:render-published});
 }
 return samples;
}
function showDetails(host,e,zone){
 const dialog=make('dialog');dialog.className='fx-ec-detail';const title=make('h2',shortName(e)),close=make('button','Close');close.type='button';close.className='btn outline';close.onclick=()=>dialog.close();dialog.append(title,make('p',e.currency+' · '+e.impact+' impact'));if(shortName(e)!==e.name)dialog.append(make('p','Official event: '+e.name));
 const d=e.utc?new Date(e.utc):null;const state=releaseState(e,Date.now());dialog.append(make('p',(d&&!['Tentative','Delayed'].includes(state)?new Intl.DateTimeFormat('en-GB',{timeZone:zone,dateStyle:'medium',timeStyle:'short'}).format(d):e.date)+' · '+state));
 const metadata=make('dl');for(const [label,v] of [['Reference period',e.reference||e.period],['Release stage',e.release_stage],['Measure',e.actual?.metric||e.previous?.metric]]){if(typeof v==='string'&&v){metadata.append(make('dt',label),make('dd',v))}}if(metadata.childNodes.length)dialog.append(metadata);if(e.attribution&&e.license){const credit=make('p',e.attribution+' · ');credit.append(link(e.license,'Reuse licence'));dialog.append(credit);}
 if(e.publishedAt&&e.publicationTimeSource&&Number.isFinite(Date.parse(e.publishedAt))){const p=make('p','Publisher-reported release: '+new Intl.DateTimeFormat('en-GB',{timeZone:zone,dateStyle:'medium',timeStyle:'medium'}).format(new Date(e.publishedAt))+' · ');p.append(link(e.publicationTimeSource,'Publication evidence ↗'));dialog.append(p);}
 const dl=make('dl');for(const [label,v] of [['Actual',e.actual],['Forecast',e.forecast],['Previous',e.previous],['Revised',e.revisedPrevious]]){dl.append(make('dt',label));const dd=make('dd');dd.append(v?valueLink(v):make('span','Not available'));if(v?.updatedAt)dd.append(make('small',' · Last updated: '+v.updatedAt));if(v?.note)dd.append(make('small',' · '+v.note));dl.append(dd)}dialog.append(dl);if(!e.secondary)dialog.append(link(e.url,'Official publisher ↗'));const s=states.get(host);if(s&&canRemind(e,Date.now())){const k=reminderKey(e),reminder=make('button');reminder.type='button';reminder.className='btn outline';const sync=()=>{reminder.textContent=s.reminders.has(k)?'Cancel reminder':'Remind me in this tab';reminder.setAttribute('aria-pressed',String(s.reminders.has(k)))};sync();reminder.onclick=()=>{if(s.reminders.has(k))s.reminders.delete(k);else if(canRemind(e,Date.now()))s.reminders.set(k,{name:shortName(e),due:Date.parse(e.utc)});sync();};dialog.append(reminder,make('small','Optional scheduled-time reminder. Keep this calendar tab open; no email, push subscription or background delivery.'));}dialog.append(close);const history=make('section','Loading official release history…');history.className='fx-ec-history';dialog.insertBefore(history,close);host.append(dialog);dialog.addEventListener('close',()=>dialog.remove(),{once:true});dialog.showModal();void renderHistory(history,e,zone);
}
// V3 presentation only: retain existing date, data, source and event semantics.
const premiumCurrencyFlags={USD:'🇺🇸',EUR:'🇪🇺',GBP:'🇬🇧',JPY:'🇯🇵',AUD:'🇦🇺',CAD:'🇨🇦',CHF:'🇨🇭',NZD:'🇳🇿',CNY:'🇨🇳'};
const premiumImpacts=['High','Medium','Low','Non-economic'];
const premiumCurrencies=Object.values(countryMap);
const premiumFilterKey='fx-calendar-desktop-filters-v3';
function readPremiumFilters(){
 try{const p=JSON.parse(localStorage.getItem(premiumFilterKey)||'null');if(p&&Array.isArray(p.impacts)&&Array.isArray(p.currencies)&&p.impacts.every(x=>premiumImpacts.includes(x))&&p.currencies.every(x=>premiumCurrencies.includes(x)))return {impacts:[...new Set(p.impacts)],currencies:[...new Set(p.currencies)]};}catch{}
 return null;
}
function premiumImpact(e){return /\b(?:bank holiday|public holiday|market holiday|holiday)\b/i.test(e.name)&&releaseApplicability(e)==='not_applicable'?'Non-economic':e.impact;}
function premiumMatches(e,p){return p.currencies.includes(e.currency)&&(p.impacts.includes(premiumImpact(e))||(e.impact==='Unrated'&&p.impacts.length===premiumImpacts.length));}
function premiumDefault(filters,exact){
 return {currencies:filters.country==='all'?[...premiumCurrencies]:[countryMap[filters.country]].filter(Boolean),impacts:exact!=='all'?premiumImpacts.filter(x=>x.toLowerCase()===exact):filters.impact==='high'?['High']:filters.impact==='medium-high'?['High','Medium']:[...premiumImpacts]};
}
function premiumButton(label,fn){const b=make('button',label);b.type='button';b.onclick=fn;return b;}
function premiumFilterDialog(host,current,onApply){
 const dialog=make('dialog');dialog.className='fx-ec-detail fx-ec-premium-filter';dialog.setAttribute('aria-label','Desktop calendar filters');
 const heading=make('h2','Filter events');dialog.append(heading,make('p','Choose currencies and impact. Changes apply only when you select Apply filters.'));
 const groups=[];
 for(const [label,values,selected] of [['Impact',premiumImpacts,current.impacts],['Currencies',premiumCurrencies,current.currencies]]){
  const field=make('fieldset'),legend=make('legend',label),actions=make('div'),items=make('div');actions.className='fx-ec-filter-actions';items.className='fx-ec-filter-grid';field.append(legend,actions,items);
  const inputs=values.map(value=>{const input=make('input'),l=make('label');input.type='checkbox';input.value=value;input.checked=selected.includes(value);l.append(input,make('span',value));items.append(l);return input;});
  actions.append(premiumButton('Select all',()=>inputs.forEach(x=>x.checked=true)),premiumButton('None',()=>inputs.forEach(x=>x.checked=false)));groups.push(inputs);dialog.append(field);
 }
 const footer=make('div');footer.className='fx-ec-filter-actions';const reset=premiumButton('Reset filters',()=>groups.flat().forEach(x=>x.checked=true));const cancel=premiumButton('Cancel',()=>dialog.close()),apply=premiumButton('Apply filters',()=>{onApply({impacts:groups[0].filter(x=>x.checked).map(x=>x.value),currencies:groups[1].filter(x=>x.checked).map(x=>x.value)});dialog.close();});apply.className='fx-ec-primary';footer.append(reset,cancel,apply);dialog.append(footer);dialog.addEventListener('close',()=>dialog.remove(),{once:true});host.append(dialog);dialog.showModal();
}
function mount(host,filters,force=false){
 if(!host)return;
 let s=states.get(host);
 if(!s){
  const toolbar=make('div');toolbar.className='ec-toolbar';const dates=make('select'),zone=make('select');dates.setAttribute('aria-label','Calendar date range');zone.setAttribute('aria-label','Calendar timezone');
  for(const [v,t] of [['forward','Today onward'],['yesterday','Yesterday'],['today','Today'],['tomorrow','Tomorrow'],['week','This week'],['next-week','Next week'],['last-week','Last week'],['all','All dates'],['custom','Custom range']]){const o=make('option',t);o.value=v;dates.append(o)}
  const deviceZone=localZone();const choices=zones.some(([v])=>v===deviceZone)?zones:[[deviceZone,'Local · '+deviceZone],...zones];
  for(const [v,t] of choices){const o=make('option',t);o.value=v;zone.append(o)}
  const prefs=readPrefs();dates.value='forward';zone.value=[...zone.options].some(o=>o.value===prefs.zone)?prefs.zone:deviceZone;
  const dateButtons=make('div');dateButtons.className='fx-ec-date-tabs';dateButtons.setAttribute('role','group');dateButtons.setAttribute('aria-label','Quick date range');for(const [v,t] of [['forward','Today onward'],['yesterday','Yesterday'],['today','Today'],['tomorrow','Tomorrow'],['week','This week'],['next-week','Next week'],['last-week','Last week']]){const btn=make('button',t);btn.type='button';btn.dataset.range=v;btn.onclick=()=>{dates.value=v;dates.onchange()};dateButtons.append(btn)}
  const custom=make('div');custom.className='fx-ec-custom';const from=make('input'),to=make('input');from.type=to.type='date';from.setAttribute('aria-label','From date');to.setAttribute('aria-label','To date');from.value=dateKey(new Date(),zone.value);to.value=from.value;custom.append(make('span','From'),from,make('span','To'),to);
  toolbar.classList.add('fx-ec-controlbar');toolbar.setAttribute('aria-label','Calendar controls');const advanced=make('details');advanced.className='fx-ec-more';advanced.append(make('summary','More options'));const options=make('div');options.className='fx-ec-more-content';options.append(make('span','Date range'),dates,custom);advanced.append(options);toolbar.append(dateButtons);const old=host.closest('.ec-enterprise')?.querySelector('section.ec-toolbar[aria-label="Calendar filters"]');if(old){for(const child of [...old.children])toolbar.append(child);old.remove()}toolbar.append(zone,advanced);const credit=make('p');credit.className='fx-ec-forecast-credit';const delayNotice=make('span','Data may be delayed. Forecasts are estimates. ');delayNotice.setAttribute('role','status');const archiveNotice=make('span');archiveNotice.setAttribute('role','status');credit.append(delayNotice,link('https://narwhalapi.com','Data by Narwhal API'),archiveNotice);const status=make('p','Loading calendar…');status.className='fx-ec-forecast-credit';status.setAttribute('role','status');status.tabIndex=-1;
  const search=make('input');search.type='search';search.placeholder='Search economic events';search.setAttribute('aria-label','Search economic events');const impactChoice=make('select');impactChoice.setAttribute('aria-label','Exact impact filter');for(const [v,t] of [['all','All impact'],['high','High only'],['medium','Medium only'],['low','Low only']]){const o=make('option',t);o.value=v;impactChoice.append(o)}options.append(search,impactChoice);
  const primary=make('div');primary.className='fx-ec-primary-tools';const upNext=premiumButton('Up Next',()=>{if(!s.tableWrap.querySelector('.fx-ec-next')){dates.value='forward';dates.onchange();}const row=s.tableWrap.querySelector('.fx-ec-next');if(row){row.scrollIntoView({block:'nearest',inline:'nearest'});row.querySelector('.fx-ec-event-button')?.focus({preventScroll:true});}else status.focus();});upNext.className='fx-ec-primary';const searchEvents=premiumButton('Search Events',()=>{advanced.open=true;search.focus();});const filterButton=premiumButton('Filter',()=>premiumFilterDialog(host,s.premiumFilters||premiumDefault(s.filters,impactChoice.value),setPremium));filterButton.className='fx-ec-desktop-filter-button';const activeFilters=make('div');activeFilters.className='fx-ec-active-filters';activeFilters.setAttribute('aria-label','Active calendar filters');primary.append(upNext,searchEvents,filterButton);toolbar.insertBefore(primary,zone);
  const tableWrap=make('div');tableWrap.className='fx-native-calendar-scroll';tableWrap.tabIndex=0;tableWrap.setAttribute('role','region');tableWrap.setAttribute('aria-label','Economic releases table');const remindersPanel=make('div');remindersPanel.setAttribute('aria-live','polite');remindersPanel.setAttribute('role','status');host.replaceChildren(toolbar,activeFilters,remindersPanel,tableWrap,credit,status);
  s={dates,zone,from,to,status,search,impactChoice,tableWrap,premiumFilters:readPremiumFilters(),reminders:new Map(),rows:[],official:[],filters,loading:false,loaded:false,lastSuccess:null,lastAttempt:0,meta:null,signature:null,day:null,nextDue:null,failed:false,archive:null,archiveStatus:'not checked'};states.set(host,s);
  const storePremium=()=>{try{if(s.premiumFilters)localStorage.setItem(premiumFilterKey,JSON.stringify(s.premiumFilters));else localStorage.removeItem(premiumFilterKey);}catch{}};
  const setPremium=p=>{s.premiumFilters=p;storePremium();paint();};
  // Existing quick presets remain authoritative when explicitly selected.
  toolbar.addEventListener('click',event=>{if(event.target.closest('[data-ec-impact]')&&s.premiumFilters){s.premiumFilters=null;storePremium();paint();}},true);
  const paint=()=>{if(!host.isConnected)return;const now=new Date(),rows=range(['all','last-week','custom','week','yesterday'].includes(s.dates.value)?retainedCalendarRows(s.archive,s.rows,now.getTime()):s.rows,s.dates.value,s.zone.value,now,s.from.value,s.to.value).filter(e=>(!s.search.value.trim()||normalizedName(e.name+' '+e.currency+' '+(countries[e.currency]||'')).includes(normalizedName(s.search.value)))&&(s.premiumFilters?premiumMatches(e,s.premiumFilters):((s.impactChoice.value==='all'||e.impact.toLowerCase()===s.impactChoice.value)&&(s.filters.country==='all'||e.currency===countryMap[s.filters.country])&&(s.impactChoice.value!=='all'||s.filters.impact==='all'||s.filters.impact==='high'&&e.impact==='High'||s.filters.impact==='medium-high'&&e.impact!=='Low')))).sort((a,b)=>(a.utc?dateKey(new Date(a.utc),s.zone.value):a.date).localeCompare(b.utc?dateKey(new Date(b.utc),s.zone.value):b.date)||(a.utc||a.date).localeCompare(b.utc||b.date));
   const count=s.premiumFilters?(premiumCurrencies.length-s.premiumFilters.currencies.length)+(premiumImpacts.length-s.premiumFilters.impacts.length):0;filterButton.textContent=count?'Filter ('+count+')':'Filter';activeFilters.replaceChildren();const dateLabel=dates.selectedOptions[0]?.textContent||'';activeFilters.append(make('span',dateLabel+(dates.value==='custom'?' · '+from.value+' – '+to.value:'')));if(s.premiumFilters){const p=s.premiumFilters;for(const [key,all] of [['currencies',premiumCurrencies],['impacts',premiumImpacts]]){if(p[key].length===all.length)continue;const chip=premiumButton((p[key].length?p[key].join(', '):'No '+key)+' ×',()=>setPremium({...s.premiumFilters,[key]:[...all]}));chip.setAttribute('aria-label','Clear '+key+' filter');activeFilters.append(chip);}if(count)activeFilters.append(premiumButton('Clear filters',()=>setPremium({currencies:[...premiumCurrencies],impacts:[...premiumImpacts]})));}else{activeFilters.append(make('span',s.filters.country==='all'?'All currencies':countryMap[s.filters.country]||''),make('span',s.impactChoice.value!=='all'?s.impactChoice.selectedOptions[0].textContent:s.filters.impact==='all'?'All events':s.filters.impact==='high'?'High only':'Medium + high'));}if(s.search.value.trim())activeFilters.append(premiumButton('Search: '+s.search.value+' ×',()=>{s.search.value='';paint()}));s.visibleRows=rows;
   const next=rows.find(e=>releaseState(e,now.getTime())==='Upcoming');s.day=dateKey(now,s.zone.value);s.nextDue=next?Date.parse(next.utc):null;
   const signature=JSON.stringify([s.day,s.zone.value,s.loaded,s.failed,rows,next?.utc,rows.map(e=>releaseState(e,now.getTime()))]);

   const available=[forecastCache,narwhalCache].some((x,i)=>x.status==='available'&&Date.now()-x.success<=(i?3660000:1800000));delayNotice.textContent=(s.failed?'Refresh unavailable. Last received data may be stale. ':'')+'Data may be delayed. Forecasts are estimates. ';s.status.textContent=(s.failed?'Refresh unavailable; showing last received data.':s.loaded?(available?'Calendar updated.':'Some forecasts may be unavailable.'):'Loading calendar…')+' '+rows.length+' events shown.';archiveNotice.textContent=s.archiveStatus==='unavailable'?' Historical data may be limited.':s.archiveStatus==='cached'||s.archiveStatus==='fallback'?' Historical data may be delayed.':'';

   if(s.signature===signature)return;s.signature=signature;const scrollLeft=s.tableWrap.scrollLeft,scrollTop=s.tableWrap.scrollTop;
   const table=make('table'),thead=make('thead'),hr=make('tr');table.className='fx-native-calendar-table';table.setAttribute('role','table');thead.setAttribute('role','rowgroup');hr.setAttribute('role','row');const cols=make('colgroup');for(const key of ['time','currency','impact','event','actual','forecast','previous']){const col=make('col');col.className='fx-ec-col-'+key;cols.append(col)}table.append(cols);for(const label of ['Time','Currency','Impact','Event','Actual','Forecast','Previous']){const th=make('th',label);th.scope='col';th.setAttribute('role','columnheader');hr.append(th)}thead.append(hr);table.append(thead);const body=make('tbody');body.setAttribute('role','rowgroup');
   let lastDate='',nextMarked=false;for(const e of rows){const d=e.utc?new Date(e.utc):null;const day=d?dateKey(d,s.zone.value):e.date;if(day!==lastDate){const group=make('tr');group.className='fx-ec-day';const cell=make('td',new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',weekday:'long',day:'numeric',month:'long',year:'numeric'}).format(new Date(day+'T00:00:00Z'))+(day===dateKey(now,s.zone.value)?' · Today':''));cell.colSpan=7;group.append(cell);body.append(group);lastDate=day}const tr=make('tr'),time=make('td');tr.className='fx-ec-release';tr.setAttribute('role','row');if(!nextMarked&&e===next){nextMarked=true;tr.classList.add('fx-ec-next');const marker=make('tr');marker.className='fx-ec-now';const cell=make('td','Next scheduled release');cell.colSpan=7;marker.append(cell);body.append(marker)}const state=releaseState(e,now.getTime());tr.dataset.releaseState=state;const dateOnly=e.scheduleStatus==='all_day'?'All Day':['Tentative','Delayed'].includes(state)?state:'Time pending';const showClock=d&&!['Tentative','Delayed'].includes(state);time.append(make('strong',showClock?new Intl.DateTimeFormat('en-GB',{timeZone:s.zone.value,hour:'2-digit',minute:'2-digit',hour12:false}).format(d):dateOnly));if(state!=='Upcoming'&&(showClock||state!==dateOnly))time.append(make('small',state));if(d&&state==='Upcoming'&&d>now){const remain=Math.ceil((d-now)/1000);const countdown=make('small',remain<3600?Math.floor(remain/60)+'m '+remain%60+'s':Math.floor(remain/3600)+'h '+Math.floor(remain%3600/60)+'m');countdown.dataset.calendarDue=String(d.getTime());time.append(countdown)}const currency=make('td');const currencyCode=make('strong',e.currency),flag=make('span',premiumCurrencyFlags[e.currency]||'');flag.className='fx-ec-flag';flag.setAttribute('aria-hidden','true');currency.append(flag,currencyCode,make('small',e.currency==='EUR'&&e.country&&e.country!=='EMU'?e.country:countries[e.currency]||''));tr.append(time,currency);const impact=make('td'),badge=make('span',e.impact);badge.className='fx-ec-impact '+e.impact.toLowerCase();impact.append(badge);tr.append(impact);const name=make('td');name.className='fx-ec-event';const details=make('button',shortName(e));details.type='button';details.className='fx-ec-event-button';details.onclick=()=>showDetails(host,e,s.zone.value);name.append(details);if(e.license&&((e.provider==='Federal Statistical Office of Germany'&&e.attribution==='Source: Destatis, Data Licence Germany – Attribution – Version 2.0')||(e.provider==='Central Statistics Office Ireland'&&e.attribution==='Source: Central Statistics Office Ireland (CC BY 4.0)')||(e.provider==='Istat'&&e.attribution==='Source: Istat (CC BY 4.0); figures extracted and formatted')||(e.provider==='ELSTAT'&&e.attribution==='Source: ELSTAT (www.statistics.gr); extracted and formatted; ELSTAT is not responsible for modifications')||(e.provider==='Statistics Austria'&&e.attribution==='Source: STATISTIK AUSTRIA; data extracted and formatted'))){name.append(make('small',e.attribution));}if(e.archived){name.append(make('small','Official archive · Impact not rated'));const regionalCredit=historyCredit(e.provider);if(regionalCredit)name.append(regionalCredit);}if(e.providerStatus==='moved')name.append(make('small','Rescheduled'));if(/\b(bank holiday|public holiday|market holiday)\b/i.test(e.name))name.append(make('small','Holiday'));else if(/\b(speech|speaks|testimony)\b/i.test(e.name))name.append(make('small','Speech / testimony'));if((e.provider==='Australian Bureau of Statistics'&&e.attribution==='Source: Australian Bureau of Statistics (adapted; CC BY 4.0)')||(e.provider==='Reserve Bank of Australia'&&/^Source: Reserve Bank of Australia 20\d{2}$/.test(e.attribution||''))||(e.provider==='Statistics Bureau of Japan'&&e.attribution==='Source: Statistics Bureau of Japan (release schedule, adapted)')||(e.provider==='Bank of Canada'&&e.attribution==='Source: Bank of Canada (schedule adapted)')||(e.provider==='Stats NZ'&&e.attribution==='This work is based on/includes Stats NZ’s data which are licensed by Stats NZ for reuse under the Creative Commons Attribution 4.0 International licence.')||(e.provider==='Eurostat'&&e.attribution==='Source: Eurostat (release schedule, adapted; CC BY 4.0)')||(e.provider==='Swiss Federal Statistical Office'&&e.attribution==='Source: Swiss Federal Statistical Office (release schedule)')||(e.provider==='National Bureau of Statistics of China'&&e.attribution==='Quoted from the website of the National Bureau of Statistics: www.stats.gov.cn')||(e.provider==='ONS'&&e.attribution==='ONS: Adapted from data from the Office for National Statistics licensed under the Open Government Licence v.3.0'))name.append(make('small',e.attribution));tr.append(name);const released=!e.cancelled&&(!d||d<=now)&&(!e.secondary||!e.scheduleUnconfirmed);addValue(tr,released?e.actual:null);const direction=released?surprise(e):null;if(direction){tr.lastElementChild.classList.add('fx-ec-'+direction);tr.lastElementChild.append(make('small',direction==='above'?'Above forecast':'Below forecast'))}addValue(tr,e.forecast,e.forecastConflict?'Sources differ':null);addValue(tr,e.previous,e.revisedPrevious?'Revised':null);if(e.revisedPrevious){const revised=tr.lastElementChild.querySelector('small');if(revised){revised.title='Revised previous: '+e.revisedPrevious.value;revised.setAttribute('aria-label','Revised previous: '+e.revisedPrevious.value);}}for(const cell of tr.cells)cell.setAttribute('role','cell');body.append(tr)}
   table.append(body);s.tableWrap.replaceChildren(rows.length?table:make('p',s.failed?'Data update unavailable; no matching cached events.':s.loaded?'No published events for these filters.':'Calendar data not yet available.'));s.tableWrap.scrollLeft=scrollLeft;s.tableWrap.scrollTop=scrollTop;
  };s.paint=paint;
  const refreshArchive=()=>{if(s.archiveStatus==='loading')return;if(!s.archive)s.archiveStatus='loading';void loadArchive().then(d=>{if(!host.isConnected)return;if(d)s.archive=d;s.archiveStatus=s.archive?(s.archive.cached?'cached':s.archive.source==='database'?'ready':'fallback'):'unavailable';paint()});paint()};s.refreshArchive=refreshArchive;
  const apply=()=>{custom.hidden=dates.value!=='custom';for(const btn of dateButtons.querySelectorAll('button'))btn.setAttribute('aria-pressed',String(btn.dataset.range===dates.value));try{localStorage.setItem(prefsKey,JSON.stringify({zone:zone.value}))}catch{}paint();if(['all','last-week','custom','week','yesterday'].includes(dates.value))refreshArchive()};
  search.oninput=paint;impactChoice.onchange=()=>{s.premiumFilters=null;storePremium();paint();};dates.onchange=zone.onchange=from.onchange=to.onchange=apply;s.reset=()=>{s.premiumFilters=null;storePremium();dates.value='forward';search.value='';impactChoice.value='all';from.value=to.value=dateKey(new Date(),zone.value);advanced.open=false;apply()};apply();
  s.load=async()=>{if(s.loading||!host.isConnected)return;s.loading=true;s.lastAttempt=Date.now();refreshArchive();const forecastRequest=Promise.all([loadForecast(),loadNarwhal()]);const ac=new AbortController(),timeout=setTimeout(()=>ac.abort(),12000);try{const res=await fetch(endpoint,{credentials:'omit',signal:ac.signal,cache:'no-store'});if(!res.ok)throw Error('API unavailable');const data=await res.json();if(data.schema!==1||!Array.isArray(data.events)||data.events.length>1000||!Number.isFinite(Date.parse(data.generatedAt)))throw Error('Invalid calendar response');if(!host.isConnected)return;s.official=data.events.filter(valid);s.loaded=true;s.lastSuccess=new Date();s.meta=data;s.failed=false;s.rows=mergeForecast(s.official,[forecastCache,narwhalCache],Date.now());paint();}catch{if(host.isConnected){s.failed=true;paint()}}finally{clearTimeout(timeout);const [secondary,narwhal]=await forecastRequest;if(host.isConnected){s.rows=mergeForecast(s.official,[secondary,narwhal],Date.now());if((secondary.success&&Date.now()-secondary.success<=1800000)||(narwhal.success&&Date.now()-narwhal.success<=3660000))s.loaded=true;paint()}s.loading=false}};
  const timer=setInterval(()=>{if(!host.isConnected){clearInterval(timer);return}for(const item of host.querySelectorAll('[data-calendar-due]')){const remain=Math.ceil((Number(item.dataset.calendarDue)-Date.now())/1000);item.textContent=remain<=0?'Awaiting release':remain<3600?Math.floor(remain/60)+'m '+remain%60+'s':Math.floor(remain/3600)+'h '+Math.floor(remain%3600/60)+'m';}const tick=Date.now();if(s.loaded&&!s.failed&&s.reminders.size){for(const message of reminderMessages(s.reminders,s.rows,tick)){const item=make('p',message+' '),dismiss=make('button','Dismiss');dismiss.type='button';dismiss.onclick=()=>item.remove();item.append(dismiss);remindersPanel.append(item);while(remindersPanel.childNodes.length>5)remindersPanel.firstChild.remove();}}if(s.day!==dateKey(new Date(tick),s.zone.value)||(s.nextDue!==null&&tick>=s.nextDue))s.paint();if(Date.now()-s.lastAttempt>=60000)s.load()},1000);
 }
 if(s.filters&&(s.filters.country!==filters.country||s.filters.impact!==filters.impact)){s.premiumFilters=null;try{localStorage.removeItem(premiumFilterKey)}catch{}}s.filters=filters;s.paint();if(force||!s.loaded)s.load();
}
// Independent archive polling: a render/countdown failure cannot suppress the network retry.
function pollArchive(){const host=document.getElementById('fx-calendar'),state=host&&states.get(host);if(state?.refreshArchive&&!historyPending&&(!historyAttempt||Date.now()-historyAttempt>=archiveRetryMs(historyCache)))state.refreshArchive();}
if(typeof document!=='undefined'&&typeof setInterval==='function'){setInterval(pollArchive,1000);window.addEventListener('online',pollArchive);document.addEventListener('visibilitychange',()=>{if(!document.hidden)pollArchive()});}
function reset(host){states.get(host)?.reset()}
mount.reset=reset;
window.FXCalendar=Object.freeze({mount});
// CI exposes private pure functions through a VM-only source transformation, never through the browser API.
})();
