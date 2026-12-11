import {acquire} from '../../narwhal-display.mjs';
const allowed=new Set(['https://forexbrokerupdates.com','https://www.forexbrokerupdates.com']);
const ttl=3600000, maxAge=3660000;
// Single-flight, fixed hourly acquisition budget per warm function instance.
// The provider's existing account credit cap is still the hard global limit.
export function createForecastCache({loader=acquire,clock=Date.now,key=()=>process.env.NARWHAL_API_KEY}={}){
 let snapshot=null,lastGood=null,pending=null,attempt=null;
 return async function read(){
  const now=clock();
  if(pending)await pending;
  else if(!snapshot||attempt===null||now-attempt>=ttl){
   attempt=now;
   pending=(async()=>{
    let result;
    try{result=await loader({key:key(),now});}
    catch{result={status:'unavailable',rows:[]};}
    const fresh={schema:1,status:result.status,generatedAt:new Date(clock()).toISOString(),events:result.rows};
    if(result.diagnostics)fresh.diagnostics=result.diagnostics;
    if(['success','partial'].includes(result.status)){lastGood=fresh;}
    snapshot=fresh;
   })().finally(()=>{pending=null});
   await pending;
  }
  const age=lastGood?clock()-Date.parse(lastGood.generatedAt):Infinity;
  if(!['success','partial'].includes(snapshot.status)&&lastGood&&age>=0&&age<=maxAge){
   // Never stamp older consensus as a fresh provider response.
   return {...lastGood,status:'partial',refreshStatus:snapshot.status,retained:true};
  }
  if(['success','partial'].includes(snapshot.status)&&clock()-Date.parse(snapshot.generatedAt)>maxAge){
   return {...snapshot,status:'expired',events:[]};
  }
  return snapshot;
 };
}
// Public response exposes only the fields required by the calendar renderer.
function publicForecastEvent(event){
 const row={};
 // Legacy matching and licence fields remain until the server-side merger replaces the browser merger.
 for(const key of ['id','date','utc','country','currency','name','period','impact','provider','url','secondary','scheduleUnconfirmed'])if(Object.hasOwn(event,key))row[key]=event[key];
 if(event.forecast&&typeof event.forecast==='object'){
  row.forecast={};
  for(const key of ['value','source','updatedAt'])if(Object.hasOwn(event.forecast,key))row.forecast[key]=event.forecast[key];
 }
 return row;
}
export function publicForecastSnapshot(snapshot){
 const status=['success','partial'].includes(snapshot.status)?snapshot.status:'unavailable';
 return {schema:1,status,generatedAt:snapshot.generatedAt,events:status==='unavailable'?[]:snapshot.events.map(publicForecastEvent),...(snapshot.retained===true&&status!=='unavailable'?{retained:true}:{})};
}
const readForecast=createForecastCache();
export default async function handler(req,res){
 const origin=req.headers.origin;
 res.setHeader('Vary','Origin');res.setHeader('X-Content-Type-Options','nosniff');res.setHeader('Cache-Control','no-store');
 if(origin&&!allowed.has(origin))return res.status(403).json({error:'Origin not allowed'});
 if(origin)res.setHeader('Access-Control-Allow-Origin',origin);
 if(req.method==='OPTIONS'){res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');return res.status(204).end();}
 if(req.method!=='GET')return res.status(405).json({error:'Method not allowed'});
 // Ignore caller-controlled query parameters. Do not forward them to the provider.
 const snapshot=await readForecast();
 const age=Math.max(0,Date.now()-Date.parse(snapshot.generatedAt));
 const remaining=snapshot.retained?Math.max(0,Math.floor((maxAge-age)/1000)):Math.max(0,Math.min(3600,Math.floor((ttl-age)/1000)));
 // Do not extend a retained forecast beyond its original freshness window.
 res.setHeader('Cache-Control','public, s-maxage='+remaining+(snapshot.retained?'':', stale-while-revalidate=60'));
 return res.status(200).json(publicForecastSnapshot(snapshot));
}
