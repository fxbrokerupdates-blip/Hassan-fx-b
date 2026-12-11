// Private authenticated evidence probe only. Never proxy, publish raw rows or archive vendor values
// without verifying per-source reuse rights. API key stays server-side.
export const NARWHAL_URL='https://api.narwhalapi.com/v1/economics/calendar';
export const CREDIT='Data by Narwhal API';
const countries=['USA','EMU','DEU','FRA','ITA','ESP','NLD','BEL','AUT','IRL','PRT','FIN','GRC','GBR','JPN','CAN','AUS','NZL','CHE','CHN'];
const curr={USA:'USD',EMU:'EUR',DEU:'EUR',FRA:'EUR',ITA:'EUR',ESP:'EUR',NLD:'EUR',BEL:'EUR',AUT:'EUR',IRL:'EUR',PRT:'EUR',FIN:'EUR',GRC:'EUR',GBR:'GBP',JPN:'JPY',CAN:'CAD',AUS:'AUD',NZL:'NZD',CHE:'CHF',CHN:'CNY'};
const isoDay=/^\d{4}-\d{2}-\d{2}$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function dateOk(s){return typeof s==='string'&&isoDay.test(s)&&Number.isFinite(Date.parse(s))&&new Date(s).toISOString().slice(0,10)===s;}
function amount(s){return typeof s==='string'&&/^[+-]?\d{1,18}(?:\.\d{1,12})?$/.test(s);}
function textField(s,n){return typeof s==='string'&&s.length>0&&s.length<=n&&!/[\u0000-\u001f]/.test(s);}
export function parsePage(data){
 if(!data||!Array.isArray(data.releases)||data.releases.length>100)throw Error('Unexpected calendar envelope');
 const rows=[];
 for(const release of data.releases){
  if(!release||!uuid.test(release.release_id||'')||!Object.hasOwn(curr,release.country)||!textField(release.name,240)||!Array.isArray(release.values)||release.values.length>80)continue;
  const at=typeof release.at==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(release.at)&&Number.isFinite(Date.parse(release.at))?new Date(release.at).toISOString():null;
  if(!at&&!dateOk(release.date))continue;
  if(release.status==='cancelled')continue;
  const measures=[];
  for(const v of release.values){
   if(!v||!textField(v.measure,160)||!textField(v.unit,100))continue;
   measures.push({measure:v.measure,unit:v.unit,period:textField(v.period,80)?v.period:(textField(release.period,80)?release.period:null),concept:textField(v.concept,100)?v.concept:null,transformation:textField(v.transformation,80)?v.transformation:null,annualized:v.annualized===true,notSeasonallyAdjusted:v.not_seasonally_adjusted===true,scale:textField(v.scale,40)?v.scale:null,valueCurrency:textField(v.currency,3)?v.currency:null,indexBase:textField(v.index_base,60)?v.index_base:null,previousRevisedFrom:amount(v.previous_revised_from)?v.previous_revised_from:null,consensus:amount(v.consensus)?v.consensus:null,actual:amount(v.actual)?v.actual:null,previous:amount(v.previous)?v.previous:null,provisional:v.provisional===true});
  }
  // A series can have multiple measures, never attach one forecast to every event or silently change the unit.
  const identity=v=>JSON.stringify([v.measure,v.unit,v.period,v.concept,v.transformation,v.annualized,v.notSeasonallyAdjusted,v.scale,v.valueCurrency,v.indexBase]);
  const unique=measures.filter((v,i,a)=>a.filter(x=>identity(x)===identity(v)).length===1);
  rows.push({releaseId:release.release_id,country:release.country,currency:curr[release.country],name:release.name,seriesId:textField(release.series_id,160)?release.series_id:null,period:textField(release.period,80)?release.period:null,at,date:at?at.slice(0,10):release.date,importance:['high','medium','low'].includes(release.importance)?release.importance:null,measures:unique,notice:release.notice??null,lastCheckedAt:release.last_checked_at??null,indicative:release.date_basis==='indicative'});
 }
 const cursor=data.next_cursor;
 if(cursor!=null&&(!textField(cursor,4096)))throw Error('Invalid cursor');
 return {rows,nextCursor:cursor??null};
}
export async function probeNarwhal({key,startDate,endDate,maxPages=6,fetcher=fetch}){
 if(typeof key!=='string'||!key.trim())return {status:'missing_credentials',calls:0};
 if(!dateOk(startDate)||!dateOk(endDate)||startDate>endDate||Date.parse(endDate)-Date.parse(startDate)>31*86400000||!Number.isInteger(maxPages)||maxPages<1||maxPages>10)throw Error('Invalid audit scope');
 const base=new URL(NARWHAL_URL);
 for(const c of countries)base.searchParams.append('countries',c);
 base.searchParams.set('start_date',startDate);base.searchParams.set('end_date',endDate);base.searchParams.set('limit','100');
 const rows=new Map(),cursors=new Set();let cursor=null,calls=0,status='complete';
 for(let page=0;page<maxPages;page++){
  const url=new URL(base);if(cursor)url.searchParams.set('cursor',cursor);
  const res=await fetcher(url,{redirect:'error',signal:AbortSignal.timeout(20000),headers:{Accept:'application/json',Authorization:'Bearer '+key}});
  calls++;
  if(!res.ok){status='http_'+res.status;break;}
  const raw=await res.text();if(raw.length>3000000)throw Error('Response exceeds bounds');
  const parsed=parsePage(JSON.parse(raw));for(const row of parsed.rows)rows.set(row.releaseId,row);
  cursor=parsed.nextCursor;if(!cursor)break;
  if(cursors.has(cursor))throw Error('Repeated pagination cursor');cursors.add(cursor);
  if(page===maxPages-1)status='page_limit_partial';
 }
 const unique=[...rows.values()],byCurrency={};
 for(const c of new Set(Object.values(curr))){
  const subset=unique.filter(r=>r.currency===c);
  byCurrency[c]={events:subset.length,eventsWithConsensus:subset.filter(r=>r.measures.some(v=>v.consensus!==null)).length,consensusMeasures:subset.reduce((n,r)=>n+r.measures.filter(v=>v.consensus!==null).length,0),eventsWithSourceNotice:subset.filter(r=>r.notice!==null).length,eventsWithActual:subset.filter(r=>r.measures.some(v=>v.actual!==null&&!v.provisional)).length};
 }
 return {status,calls,events:unique.length,withConsensus:unique.filter(r=>r.measures.some(v=>v.consensus!==null)).length,byCurrency,credit:CREDIT,storage:'not enabled; record-level rights must be checked'};
}
