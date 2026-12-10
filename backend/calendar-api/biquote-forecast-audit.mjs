import {pathToFileURL} from 'node:url';
const currencies={US:'USD',EU:'EUR',GB:'GBP',JP:'JPY',CA:'CAD',AU:'AUD',NZ:'NZD',CH:'CHF',CN:'CNY'};
const base='https://biquote.io/api/calendar';
export function summarize(rows,start,end,now){
 if(!Array.isArray(rows)||rows.length>500)throw Error('Invalid calendar response');
 const unique=new Map();
 for(const e of rows){
  if(!e||typeof e.id!=='string'||e.id.length>240||typeof e.name!=='string'||!e.name.trim()||!currencies[e.countryCode]||currencies[e.countryCode]!==e.currency||!['low','medium','high'].includes(e.importance)||!['event','indicator'].includes(e.type)||typeof e.time!=='string')continue;
  const t=Date.parse(e.time);
  if(!Number.isFinite(t)||t<start||t>end)continue;
  const valid=typeof e.forecast==='number'&&Number.isFinite(e.forecast);
  // Only count timed genuine vendor forecast fields; never copy previous.
  unique.set(e.id,{currency:e.currency,impact:e.importance,forecast:valid,exact:e.timeMode==='exact',upcoming:t>now});
 }
 return [...unique.values()];
}
async function read(url,fetcher){
 const res=await fetcher(url,{redirect:'error',signal:AbortSignal.timeout(12000),headers:{Accept:'application/json','User-Agent':'FXBrokerUpdates permitted private forecast coverage test'}});
 if(!res.ok)throw Error('HTTP '+res.status);
 const raw=await res.text();if(raw.length>2000000)throw Error('Response exceeds bounds');return JSON.parse(raw);
}
export async function auditBiquote(fetcher=fetch,now=Date.now()){
 const byCurrency={},failures=[];
 // A request per country, bounded to seven days; no raw data is retained or republished.
 for(const [country,currency] of Object.entries(currencies)){
  const u=new URL(base),from=now-86400000,to=now+7*86400000;
  for(const [k,v] of Object.entries({countries:country,from:new Date(from).toISOString(),to:new Date(to).toISOString(),importance:'medium',limit:'500'}))u.searchParams.set(k,v);
  try{
   const raw=await read(u,fetcher);
   if(raw.length===500)throw Error('Truncated response');
   const rows=summarize(raw,from,to,now).filter(e=>e.currency===currency);
   byCurrency[currency]={events:rows.length,forecasts:rows.filter(e=>e.forecast).length,upcomingExactForecasts:rows.filter(e=>e.forecast&&e.upcoming&&e.exact).length,highForecasts:rows.filter(e=>e.forecast&&e.impact==='high').length};
  }catch(e){failures.push({currency,error:e.name==='TimeoutError'?'timeout':String(e.message).slice(0,150)});if(failures.length===2&&!Object.keys(byCurrency).length)break;}
 }
 return {byCurrency,failures,totalForecasts:Object.values(byCurrency).reduce((n,r)=>n+r.forecasts,0),upcomingExactForecasts:Object.values(byCurrency).reduce((n,r)=>n+r.upcomingExactForecasts,0),scope:'medium/high, previous 24h and next seven days; no permission for downstream storage assumed'};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const result=await auditBiquote();
 console.log('BIQUOTE_FORECAST_AUDIT '+JSON.stringify(result));
 if(result.failures.length||!result.totalForecasts)process.exitCode=1;
}
