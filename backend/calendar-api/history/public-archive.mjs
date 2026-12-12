// Append only authorized, source-linked economic observations; no consensus or private data.
import {readFile,writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {appendRegionalVintages} from './public-archive-regional-vintages.mjs';
import {fetchBlsMirrorRows,fetchBocMirrorRows} from '../bls-mirror.mjs';
const API='https://fx-broker-calendar-api.vercel.app/api/calendar/public';
const regionalSeries={ 'Australian Bureau of Statistics':{'Australian CPI, annual change':'au-cpi-yoy','Australian trimmed mean CPI, annual change':'au-trimmed-cpi-yoy','Australian CPI, original monthly change':'au-cpi-mom-original','Australian CPI, seasonally adjusted monthly change':'au-cpi-mom-sa'}, 'National Bureau of Statistics of China':{'China CPI, year on year':'cn-cpi-yoy','China CPI, month on month':'cn-cpi-mom','China core CPI, year on year':'cn-core-cpi-yoy'}};
const sources={'Australian Bureau of Statistics':['AUD','www.abs.gov.au'],'National Bureau of Statistics of China':['CNY','www.stats.gov.cn'],'BLS':['USD','www.bls.gov'],'BEA':['USD','www.bea.gov'],'ONS':['GBP','www.ons.gov.uk'],'Eurostat':['EUR','ec.europa.eu'],'Reserve Bank of Australia':['AUD','www.rba.gov.au'],'Bank of Canada':['CAD','www.bankofcanada.ca'],'Stats NZ':['NZD','www.stats.govt.nz'],'Statistics Bureau of Japan':['JPY','www.stat.go.jp'],'Swiss Federal Statistical Office':['CHF','www.bfs.admin.ch']};
const months=['january','february','march','april','may','june','july','august','september','october','november','december'];
const fieldMap=[['actual','actual'],['previous','previous'],['revisedPrevious','revised_previous']];
const validValue=v=>typeof v==='string'&&/^[+-]?\d+(?:\.\d+)?%(?: annualized)?$/.test(v)&&Math.abs(parseFloat(v))<=200;
function sourceAllowed(provider,raw){try{const u=new URL(raw);if(u.protocol!=='https:'||u.hostname!==sources[provider]?.[1]||u.port||u.username||u.password||u.hash)return false;
 if(provider==='Eurostat')return u.pathname==='/eurostat/product'&&/^\?code=\d+-\d{8}-ap$/.test(u.search);
 if(u.search)return false;
 if(provider==='Stats NZ')return /^\/information-releases\/consumers-price-index-(?:march|june|september|december)-\d{4}-quarter\/$/.test(u.pathname);
 if(provider==='Statistics Bureau of Japan')return /^\/info\/mail\/pdf\/\d{8}_no\d+\.pdf$/.test(u.pathname);
 if(provider==='Swiss Federal Statistical Office')return /^\/en\/newnsb\/[A-Za-z0-9_-]+$/.test(u.pathname);
 if(provider==='Australian Bureau of Statistics')return /^\/statistics\/economy\/price-indexes-and-inflation\/consumer-price-index-australia\/[a-z]{3}-\d{4}\/?$/.test(u.pathname);
 if(provider==='National Bureau of Statistics of China')return /^\/(?:sj\/(?:zxfb|sjjd|zxfbhjd)|english\/PressRelease)\/\d{6}\/t\d{8}_\d+\.html$/.test(u.pathname);
 if(provider==='BLS')return /^\/news\.release\/archives\/cpi_\d{8}\.htm$/.test(u.pathname);
 if(provider==='BEA')return /^\/news\/\d{4}\/[a-z0-9-]+\/?$/.test(u.pathname)||/^\/sites\/default\/files\/\d{4}-\d{2}\/gdp[1-4]q\d{2}-(?:adv|2nd|3rd)\.pdf$/.test(u.pathname);
 if(provider==='ONS')return /^\/(?:economy|businessindustryandtrade)\/[a-z0-9]+\/bulletins\/[a-z0-9]+\/[a-z0-9]+\/?$/.test(u.pathname);
 if(provider==='Reserve Bank of Australia')return /^\/(?:media-releases\/\d{4}\/mr-[0-9-]+\.html|statistics\/cash-rate\/?)$/.test(u.pathname);
 if(provider==='Bank of Canada')return /^\/(?:core-functions\/monetary-policy\/key-interest-rate\/?|\d{4}\/\d{2}\/fad-press-release-\d{4}-\d{2}-\d{2}\/?)$/.test(u.pathname);
 return false;}catch{return false;}}
function identity(e,key,metric){
 const date=e.date,year=Number(date.slice(0,4)),releaseMonth=Number(date.slice(5,7)),name=e.name.toLowerCase();
 if(key==='rba-cash-rate-target'||key==='overnight-rate-target')return {reference_period:date,release_stage:'decision'};
 if(key==='real-gdp-saar'||key==='uk-gdp-qoq'||key==='uk-gdp-yoy'||key==='ea-gdp-qoq'){
  const q=name.match(/\bq([1-4])\b/);if(!q)return null;let y=year;if(Number(q[1])>Math.ceil(releaseMonth/3))y--;
  let stage=key==='real-gdp-saar'?name.match(/\b(advance|second|third) estimate\b/)?.[1]:key==='ea-gdp-qoq'?(name.includes(' flash ')?'advance':name.includes(' final ')?'final':null):'initial';
  if(!stage)return null;
  if(key==='real-gdp-saar'&&!new RegExp(q[1]+'(?:st|nd|rd|th)-quarter(?:-and-year)?-'+y+'(?:/|$|-)', 'i').test(e.actual.source))return null;
  return {reference_period:y+'-Q'+q[1],release_stage:stage};
 }
 const m=name.match(new RegExp(' — ('+months.join('|')+')(?: (flash|final))? \\('));if(!m)return null;
 const month=months.indexOf(m[1])+1,y=month>releaseMonth?year-1:year,lag=(year-y)*12+releaseMonth-month;
 if(lag<0||lag>3)return null;
 if(e.provider==='BEA'&&!e.actual.source.includes('-'+m[1]+'-'+y))return null;
 if(e.provider==='Australian Bureau of Statistics'&&!e.actual.source.replace(/\/$/,'').endsWith('/'+m[1].slice(0,3)+'-'+y))return null;
 if(e.provider==='ONS'&&!e.actual.source.endsWith('/'+m[1]+y)&&!e.actual.source.endsWith('/'+m[1]+y+'/'))return null;
 return {reference_period:y+'-'+String(month).padStart(2,'0'),release_stage:m[2]==='flash'?'advance':m[2]==='final'?'final':'initial'};
}
function healthKey(e,key){
 if(e.provider==='Australian Bureau of Statistics')return 'ABS-CPI';
 if(e.provider==='BEA')return key==='real-gdp-saar'?'BEA-GDP':'BEA-PCE';
 if(e.provider==='ONS')return key.includes('cpi')?'ONS-CPI':key==='uk-gdp-mom'?'ONS-GDP-Monthly':key.includes('retail')?'ONS-Retail':'ONS-GDP-Quarterly';
 return {'Eurostat':'Eurostat-Published','Reserve Bank of Australia':'RBA-Actual','Bank of Canada':'BOC-Policy'}[e.provider];
}
const rowKey=r=>JSON.stringify([r.provider,r.currency,r.series_key,r.reference_period,r.release_stage,r.released_at,r.value_kind,r.metric,r.value_text,r.source_url]);
export function appendArchive(seed,feed,now=new Date()){
 if(seed?.schema!==1||seed.mode!=='dated-official-archive-snapshot'||!Array.isArray(seed.rows)||seed.rows.length<275||seed.rows.length>25000)throw Error('Invalid archive seed');
 if(feed?.schema!==1||!Array.isArray(feed.events)||feed.events.length>1000||!Number.isFinite(Date.parse(feed.generatedAt))||Math.abs(now-Date.parse(feed.generatedAt))>1800000)throw Error('Invalid or stale official response');
 const keys=new Set(),registry=new Map(),rows=[];
 for(const r of seed.rows){
  if(!sources[r.provider]||r.currency!==sources[r.provider][0]||!validValue(r.value_text)||!sourceAllowed(r.provider,r.source_url)||!['actual','previous','revised_previous'].includes(r.value_kind)||typeof r.series_key!=='string'||typeof r.metric!=='string'||!Number.isFinite(Date.parse(r.released_at))||Date.parse(r.released_at)>now)throw Error('Invalid stored observation');
  const k=r.provider+'|'+r.currency+'|'+r.metric;if(registry.has(k)&&registry.get(k)!==r.series_key)throw Error('Ambiguous archive identity');registry.set(k,r.series_key);
  const normalized={...r,released_at:new Date(r.released_at).toISOString().replace('.000Z','Z')};
  const hash=rowKey(normalized);if(!keys.has(hash)){keys.add(hash);rows.push(normalized);}
 }
 const count=rows.length;if(count!==seed.rows.length)throw Error('Duplicate baseline');
 for(const [provider,metrics] of Object.entries(regionalSeries))for(const [metric,key] of Object.entries(metrics))registry.set(provider+'|'+sources[provider][0]+'|'+metric,key);
 for(const e of feed.events){
  if(!e||e.provider==='BLS'||e.cancelled||e.secondary||e.scheduleUnconfirmed||!sources[e.provider]||sources[e.provider][0]!==e.currency||!e.utc||!Number.isFinite(Date.parse(e.utc))||Date.parse(e.utc)>now||typeof e.name!=='string'||!e.actual?.metric||!validValue(e.actual.value)||!sourceAllowed(e.provider,e.actual.source)||!/^\d{4}-\d{2}-\d{2}$/.test(e.date))continue;
  const metric=e.actual.metric,key=registry.get(e.provider+'|'+e.currency+'|'+metric);if(!key)continue;
  const h=feed.sourceHealth?.[healthKey(e,key)];if(h?.status!=='success'||!Number.isFinite(Date.parse(h.lastSuccess))||Math.abs(now-Date.parse(h.lastSuccess))>7200000)continue;
  const id=identity(e,key,metric);if(!id)continue;
  for(const [field,kind] of fieldMap){const v=e[field];if(v?.metric!==metric||!validValue(v.value)||!sourceAllowed(e.provider,v.source))continue;
   const row={provider:e.provider,currency:e.currency,series_key:key,...id,released_at:new Date(e.utc).toISOString().replace('.000Z','Z'),value_kind:kind,metric,value_text:v.value,source_url:v.source,observed_at:now.toISOString()};
   const hash=rowKey(row);if(keys.has(hash))continue;
   // Avoid a duplicate reading solely due to a changed citation; retain independently different readings.
   if(rows.some(r=>r.provider===row.provider&&r.series_key===row.series_key&&r.reference_period===row.reference_period&&r.release_stage===row.release_stage&&r.released_at===row.released_at&&r.value_kind===row.value_kind&&r.metric===row.metric&&r.value_text===row.value_text))continue;
   keys.add(hash);rows.push(row);
  }
 }
 if(rows.length>25000)throw Error('Archive capacity gate reached');
 return {archive:{...seed,asOf:rows.length>count?now.toISOString().slice(0,10):seed.asOf,rows},added:rows.length-count};
}
export function appendBlsArchive(seed,bls,now=new Date()){
 const rows=[...seed.rows],keys=new Set(rows.map(rowKey)),count=rows.length;
 for(const r of bls){const hash=rowKey(r);if(!keys.has(hash)){keys.add(hash);rows.push(r);}}
 if(rows.length>25000)throw Error('Archive capacity gate reached');
 return {archive:{...seed,asOf:rows.length>count?now.toISOString().slice(0,10):seed.asOf,rows},added:rows.length-count};
}
async function fetchOfficial(){
 const r=await fetch(API,{redirect:'error',signal:AbortSignal.timeout(25000),headers:{Accept:'application/json'}});
 if(!r.ok)throw Error('Calendar HTTP '+r.status);const raw=await r.text();if(raw.length>2000000)throw Error('Response exceeds bound');return JSON.parse(raw);
}
// Validate the retained archive before allowing any independent source to append.
export async function collectArchive(seed,{official=fetchOfficial,bls=fetchBlsMirrorRows,boc=fetchBocMirrorRows,now=()=>new Date(),regionalAuthorized=false}={}){
 const results=await Promise.allSettled([Promise.resolve().then(()=>official()),Promise.resolve().then(()=>bls()),Promise.resolve().then(()=>boc())]);
 const stamp=now();
 let archive=appendArchive(seed,{schema:1,generatedAt:stamp.toISOString(),events:[]},stamp).archive,added=0;
 if(regionalAuthorized){const regional=appendRegionalVintages(archive,stamp);archive=regional.archive;added+=regional.added;}
 const health={},names=['official','BLS','BOC'];let sourceHealth={};
 for(const [i,result] of results.entries()){
  const source=names[i];
  if(result.status!=='fulfilled'||(i>0&&(!Array.isArray(result.value)||!result.value.length))){health[source]='unavailable';continue;}
  try{
   const next=i===0?appendArchive(archive,result.value,stamp):appendBlsArchive(archive,result.value,stamp);
   archive=next.archive;added+=next.added;health[source]='success';
   if(i===0)sourceHealth=Object.fromEntries(Object.entries(result.value.sourceHealth||{}).map(([k,v])=>[k,v.status]));
  }catch(error){if(error.message==='Archive capacity gate reached')throw error;health[source]='rejected';}
 }
 if(!Object.values(health).includes('success'))throw Error('All official archive sources unavailable or rejected; retained data unchanged');
 return {archive,added,health,sourceHealth};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const path=process.argv[2];if(!path)throw Error('Archive path required');
 const seed=JSON.parse(await readFile(path,'utf8'));
 const {archive,added,health,sourceHealth}=await collectArchive(seed,{regionalAuthorized:process.env.FX_REGIONAL_ARCHIVE_ACTIVATED==='true'});
 if(added)await writeFile(path,JSON.stringify(archive)+'\n');
 console.log(JSON.stringify({officialRows:archive.rows.length,added,series:new Set(archive.rows.map(r=>r.provider+'|'+r.series_key)).size,health,sourceHealth}));
}
