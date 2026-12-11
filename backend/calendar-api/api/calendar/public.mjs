import {readFile} from 'node:fs/promises';
import {BLS_FEED,BEA_FEED,parseBlsCalendar,parseBeaCalendar,mergeCollectedEvents} from '../../official-calendar.mjs';
import {onsFeed,parseOnsCalendar} from '../../ons-calendar.mjs';
import {BEA_CURRENT,BOC_POLICY,findGdpRelease,parseGdpRelease,parseBocPolicy,enrichOfficialMacro,blsCpiArchive,parseBlsCpi,mergeBlsCpi,bocPressUrl,parseBocPress} from '../../macro-actuals.mjs';
import {ECB_CALENDAR,parseEcbSchedule,mergeEcbSchedule} from '../../ecb-calendar.mjs';
import {RBA_SCHEDULE,parseRbaSchedule,mergeRbaSchedule} from '../../rba-calendar.mjs';
import {JP_LABOUR,parseJapanLabour,mergeJapanSchedule} from '../../japan-calendar.mjs';
import {mergeCadSchedule,cadScheduleFallback} from '../../cad-schedule-fallback.mjs';
import {PCE_INDEX,findPceLinks,parsePce,enrichPce,priorPceLink,comparePceVintages} from '../../bea-pce.mjs';
import {cpiReference,bulletinLink,parseCpiBulletin,mergeOnsCpi} from '../../ons-cpi.mjs';
import {onsMacroIdentity,macroBulletinLink,parseOnsMacro,mergeOnsMacro} from '../../ons-macro.mjs';
import {RBA_RATES,RBA_DECISIONS,decisionDates,cashRateDecisions,mergeRbaActuals} from '../../rba-actuals.mjs';
import {EUROSTAT_NEWS,parseEurostatNews,mergeEurostatNews} from '../../eurostat-news.mjs';
import {fetchBlsMirrorRows,blsMirrorEvents,fetchBocMirrorRows,bocMirrorEvents} from '../../bls-mirror.mjs';
import {ABS_CPI,parseAbsCpi,mergeRegionalCpi} from '../../asia-cpi.mjs';
const allowed=new Set(['https://forexbrokerupdates.com','https://www.forexbrokerupdates.com']);
const snapshot=JSON.parse(await readFile(new URL('../../snapshot.json',import.meta.url),'utf8'));
const cache=new Map(),pending=new Map();
async function download(url,accept='text/calendar'){
 const res=await fetch(url,{redirect:'error',signal:AbortSignal.timeout(10000),headers:{Accept:accept,'User-Agent':'FXBrokerUpdates calendar subscription'}});
 if(!res.ok||!res.body)throw Error('Feed unavailable');
 const reader=res.body.getReader();let size=0;const chunks=[];
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>2000000)throw Error('Feed exceeds limit');chunks.push(value)}}finally{await reader.cancel().catch(()=>{})}
 return Buffer.concat(chunks).toString('utf8');
}
async function collect(provider,url,parse,now,loader=download){
 const old=cache.get(provider);
 if(old&&now.getTime()-old.attempt<(old.status==='success'?3600000:300000))return old;
 if(pending.has(provider))return pending.get(provider);
 const task=(async()=>{
  let record;
  try{const rows=parse(await loader(url));record={rows,attempt:now.getTime(),lastSuccess:new Date().toISOString(),status:'success'};}
  catch{record={rows:old?.lastSuccess&&now.getTime()-Date.parse(old.lastSuccess)<24*3600000?old.rows:[],attempt:now.getTime(),lastSuccess:old?.lastSuccess??null,status:'unavailable'};}
  cache.set(provider,record);return record;
 })();pending.set(provider,task);try{return await task}finally{pending.delete(provider)}
}
// Explicitly project the calendar display contract. Do not spread arbitrary collector metadata.
export function publicOfficialEvent(event){
 const result={};
 for(const key of ['id','date','utc','currency','country','name','provider','url','impact','reference','period','series_key','release_stage','scheduleStatus','scheduleUnconfirmed','cancelled','publishedAt','publicationTimeSource','attribution','license','forecastConflict','secondary','confidence','providerStatus'])if(Object.hasOwn(event,key))result[key]=event[key];
 for(const field of ['actual','forecast','previous','revisedPrevious']){
  const value=event[field];
  if(!value||typeof value!=='object')continue;
  const projected={};
  for(const key of ['value','source','metric','note','updatedAt'])if(Object.hasOwn(value,key))projected[key]=value[key];
  result[field]=projected;
 }
 return result;
}
export default async function handler(req,res){
 const origin=req.headers.origin;
 res.setHeader('Vary','Origin');res.setHeader('X-Content-Type-Options','nosniff');res.setHeader('Cache-Control','no-store');
 if(origin&&!allowed.has(origin))return res.status(403).json({error:'Origin not allowed'});
 if(origin)res.setHeader('Access-Control-Allow-Origin',origin);
 if(req.method==='OPTIONS'){res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');res.setHeader('Access-Control-Max-Age','600');return res.status(204).end();}
 if(req.method!=='GET'){res.setHeader('Allow','GET, OPTIONS');return res.status(405).json({error:'Method not allowed'});}
 const now=new Date(),[bls,bea,ons,gdp,policy,ecb,rba,jp,pce]=await Promise.all([collect('BLS',BLS_FEED,parseBlsCalendar,now),collect('BEA',BEA_FEED,parseBeaCalendar,now),collect('ONS',null,x=>x,now,async()=>{
  const rows=new Map();
  for(const type of ['type-upcoming','type-published','type-cancelled']){
   const response=await download(onsFeed(now,type),'application/json');
   for(const row of parseOnsCalendar(response))rows.set(row.uid,row);
  }
  return [...rows.values()];
 }),collect('BEA-GDP',null,x=>x,now,async()=>{const url=findGdpRelease(await download(BEA_CURRENT,'text/html'));return [parseGdpRelease(await download(url,'text/html'),url)];}),collect('BOC-Policy',null,x=>x,now,async()=>{try{return parseBocPolicy(await download(BOC_POLICY,'text/html'))}catch{const candidates=cadScheduleFallback().filter(e=>Date.parse(e.utc)<=now.getTime()&&Date.parse(e.date)>=now.getTime()-120*86400000).sort((a,b)=>b.date.localeCompare(a.date)).slice(0,2);const result=await Promise.allSettled(candidates.map(async e=>parseBocPress(await download(bocPressUrl(e.date),'text/html'),e.date)));const rows=result.filter(r=>r.status==='fulfilled').map(r=>r.value);if(!rows.length)throw Error('Policy releases unavailable');return rows}}),collect('ECB',ECB_CALENDAR,parseEcbSchedule,now,u=>download(u,'text/html')),collect('RBA',RBA_SCHEDULE,parseRbaSchedule,now,u=>download(u,'text/html')),collect('Japan-Labour',JP_LABOUR,parseJapanLabour,now,u=>download(u,'text/html')),collect('BEA-PCE',null,x=>x,now,async()=>{const links=findPceLinks(await download(PCE_INDEX,'text/html'));if(links.length!==1)throw Error('Ambiguous current PCE release');const latest=parsePce(await download(links[0],'text/html'),links[0],now);try{const prior=priorPceLink(latest,findPceLinks(await download('https://www.bea.gov/news/schedule/full','text/html')));if(prior)return comparePceVintages(latest,parsePce(await download(prior,'text/html'),prior,now));}catch{}return latest;})]);
 // Recover all supported releases in the public 31-day window, not only the latest.
 // Bound the load to two publications per series, using independent failure handling.
 const recoverOns=async(candidates,loader)=>{
  const rows=[],errors=[];
  for(const release of candidates.slice(0,2)){try{rows.push(...await loader(release))}catch(error){errors.push(String(error.message||error));}}
  if(!rows.length||errors.length===Math.min(candidates.length,2))throw Error('No verified ONS results');
  return rows;
 };
 const published=ons.rows.filter(e=>!e.cancelled&&e.utc&&Date.parse(e.utc)<=now.getTime()&&Date.parse(e.date)>=now.getTime()-31*86400000).sort((a,b)=>Date.parse(b.utc)-Date.parse(a.utc));
 const onsTask=Promise.all([
  collect('ONS-CPI',null,x=>x,now,async()=>{if(ons.status!=='success')throw Error('ONS schedule unavailable');return recoverOns(published.filter(e=>cpiReference(e.name)),async release=>{const url=bulletinLink(await download(release.url,'text/html'),release);return parseCpiBulletin(await download(url,'text/html'),url,release,now);});}),
  ...['monthly','retail','quarterly'].map(kind=>collect('ONS-'+kind,null,x=>x,now,async()=>{if(ons.status!=='success')throw Error('ONS schedule unavailable');return recoverOns(published.filter(e=>onsMacroIdentity(e)?.kind===kind),async release=>{const url=macroBulletinLink(await download(release.url,'text/html'),release);return parseOnsMacro(await download(url,'text/html'),url,release,now);});}))
 ]);
 const rbaActualTask=collect('RBA-Actual',null,x=>x,now,async()=>{
  const year=Number(new Intl.DateTimeFormat('en',{timeZone:'Australia/Sydney',year:'numeric'}).format(now));
  const [rates,current]=await Promise.all([download(RBA_RATES,'text/html'),download(RBA_DECISIONS,'text/html')]);
  return cashRateDecisions(rates,decisionDates(current,year),now);
 });
 const eurostatTask=collect('Eurostat-Published',EUROSTAT_NEWS,x=>parseEurostatNews(x,now),now,u=>download(u,'text/html'));
 const blsCpiTask=collect('BLS-CPI',null,x=>x,now,async()=>{
  const unique=new Map();
  for(const e of [...snapshot.events,...bls.rows])if(e.provider==='BLS'&&/^CPI — [A-Za-z]+$/.test(e.name)&&e.utc&&!e.cancelled&&Date.parse(e.utc)<=now.getTime()&&Date.parse(e.date)>=now.getTime()-31*86400000)unique.set(e.date,e);
  const releases=[...unique.values()].sort((a,b)=>b.date.localeCompare(a.date)).slice(0,2);
  const result=await Promise.allSettled(releases.map(async e=>parseBlsCpi(await download(blsCpiArchive(e.date),'text/html'),e,now)));
  const rows=result.filter(r=>r.status==='fulfilled').map(r=>r.value);if(!rows.length)throw Error('Official CPI archive unavailable');return rows;
 });
 const blsMirrorTask=collect('BLS-CPI-Mirror',null,x=>x,now,async()=>{const rows=blsMirrorEvents(await fetchBlsMirrorRows(now));if(!rows.length)throw Error('Empty official mirror');return rows;});
 const bocMirrorTask=collect('BOC-Policy-Mirror',null,x=>x,now,async()=>{const rows=bocMirrorEvents(await fetchBocMirrorRows(now));if(!rows.length)throw Error('Empty official BOC mirror');return rows;});
 const absTask=collect('ABS-CPI',null,x=>x,now,async()=>parseAbsCpi(await download(ABS_CPI+'latest-release','text/html'),now));
 const [[cpi,...macro],rbaActual,eurostat,blsCpi,blsMirror,bocMirror,abs]=await Promise.all([onsTask,rbaActualTask,eurostatTask,blsCpiTask,blsMirrorTask,bocMirrorTask,absTask]);
 const records={BLS:bls,BEA:bea,ONS:ons,ECB:ecb,'Reserve Bank of Australia':rba,'Statistics Bureau of Japan':jp},collected=[...bls.rows,...bea.rows,...ons.rows],fresh=new Set(Object.entries(records).filter(([,r])=>r.status==='success'&&now.getTime()-Date.parse(r.lastSuccess)<24*3600000).map(([p])=>p));
 const rows=mergeBlsCpi(mergeEurostatNews(mergeRbaActuals(mergeOnsMacro(mergeOnsCpi(enrichPce(mergeJapanSchedule(mergeRbaSchedule(mergeEcbSchedule(enrichOfficialMacro(mergeCadSchedule(mergeCollectedEvents(snapshot.events,collected)),gdp.rows,[...policy.rows,...bocMirror.rows],now),ecb.rows),rba.rows),jp.rows),pce.rows,now),cpi.rows),macro.flatMap(r=>r.rows)),rbaActual.rows),eurostat.rows),[...snapshot.events.filter(e=>e.provider==='BLS'&&/^CPI — [A-Za-z]+ \(month on month\)$/.test(e.name)&&e.actual&&e.utc&&Date.parse(e.utc)<=now.getTime()),...blsMirror.rows,...blsCpi.rows]);
 const events=mergeRegionalCpi(rows,abs.rows).filter(e=>{const t=Date.parse(e.date);return t>=now.getTime()-31*86400000&&t<=now.getTime()+61*86400000}).map(e=>{
 const upcoming=!e.utc?e.date>=now.toISOString().slice(0,10):Date.parse(e.utc)>now.getTime();
 const confirmed=!!e.uid&&!!e.utc&&fresh.has(e.provider);
 const {uid,sequence,reference,...publicRow}=e;
 const verifiedReference=typeof reference==='string'&&/^(?:\d{4}-(?:0[1-9]|1[0-2])(?:-(?:0[1-9]|[12]\d|3[01]))?|\d{4}-Q[1-4]|\d{4})$/.test(reference)?reference:undefined;
 return publicOfficialEvent({...publicRow,reference:verifiedReference,scheduleUnconfirmed:!!e.scheduleUnconfirmed||upcoming&&!confirmed,cancelled:!!e.cancelled,actual:upcoming?undefined:e.actual,revisedPrevious:upcoming?undefined:e.revisedPrevious});
 }).sort((a,b)=>(a.utc||a.date).localeCompare(b.utc||b.date)).slice(0,1000);
 // Shared CDN caching is intentional; upstream official subscription is not fetched on every browser refresh.
 res.setHeader('Cache-Control','public, s-maxage=900, stale-while-revalidate=60');
 return res.status(200).json({schema:1,generatedAt:now.toISOString(),assembledAt:new Date().toISOString(),scheduleChecked:snapshot.scheduleChecked,sourceHealth:Object.fromEntries(Object.entries({...records,'BLS-CPI':blsCpi,'BLS-CPI-Mirror':blsMirror,'BEA-GDP':gdp,'BOC-Policy':policy,'BOC-Policy-Mirror':bocMirror,'BEA-PCE':pce,'ONS-CPI':cpi,'ONS-GDP-Monthly':macro[0],'ONS-Retail':macro[1],'ONS-GDP-Quarterly':macro[2],'RBA-Actual':rbaActual,'ABS-CPI':abs,'Eurostat-Published':eurostat}).map(([p,r])=>[p,{status:r.status,lastSuccess:r.lastSuccess,events:r.rows.length}])),mode:fresh.size?'official-schedule':'curated-only',events});
}
