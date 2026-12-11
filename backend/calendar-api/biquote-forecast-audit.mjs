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
 const byCurrency={},failures=[],candidates=[];
 // A request per country, bounded to seven days; no raw data is retained or republished.
 for(const [country,currency] of Object.entries(currencies)){
  const u=new URL(base),from=now-86400000,to=now+7*86400000;
  for(const [k,v] of Object.entries({countries:country,from:new Date(from).toISOString(),to:new Date(to).toISOString(),importance:'medium',limit:'500'}))u.searchParams.set(k,v);
  try{
   const raw=await read(u,fetcher);
   if(raw.length===500)throw Error('Truncated response');
   const rows=summarize(raw,from,to,now).filter(e=>e.currency===currency);
   for(const e of raw){if(e&&e.currency===currency&&e.countryCode===country&&e.timeMode==='exact'&&typeof e.forecast==='number'&&Number.isFinite(e.forecast)&&typeof e.name==='string'&&['high','medium'].includes(e.importance)&&['event','indicator'].includes(e.type)&&Date.parse(e.time)>=now&&Date.parse(e.time)<=to)candidates.push(e);}
   byCurrency[currency]={events:rows.length,forecasts:rows.filter(e=>e.forecast).length,upcomingExactForecasts:rows.filter(e=>e.forecast&&e.upcoming&&e.exact).length,highForecasts:rows.filter(e=>e.forecast&&e.impact==='high').length};
  }catch(e){failures.push({currency,error:e.name==='TimeoutError'?'timeout':String(e.message).slice(0,150)});if(failures.length===2&&!Object.keys(byCurrency).length)break;}
 }
 let recovery={status:'not measured'};
 if(candidates.length){
  try{
   const smt=await read('https://showmytrades.com/api/public/calendar/v1?impact=all&days=30&format=json',fetcher);
   if(!Array.isArray(smt.events)||smt.events.length>5000)throw Error('Invalid reference');
   const normalized=v=>v.normalize('NFKC').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim().replace(/ month on month$| m m$| m o m$/,' mom').replace(/ year on year$| y y$| y o y$/,' yoy');
   const basis=(name,currency)=>{
    const n=normalized(name);
    const aliases={'consumer price index mom':'cpi mom','consumer price index yoy':'cpi yoy','inflation rate mom':'cpi mom','inflation rate yoy':'cpi yoy','non farm payrolls':'nonfarm payrolls','non farm employment change':'nonfarm payrolls','consumer price index ex food energy mom':'core cpi mom','consumer price index ex food energy yoy':'core cpi yoy','core consumer price index mom':'core cpi mom','core consumer price index yoy':'core cpi yoy'};
    return currency==='EUR'?n:(aliases[n]||n);
   };
   const ref=smt.events.filter(e=>typeof e.title==='string'&&typeof e.time==='string'&&['scheduled','moved'].includes(e.status));
   const result={status:'measured',candidateUnique:0,matchedMissing:0,matchedAlready:0,unmatchedOrAmbiguous:0,highMatchedMissing:0};
   const seen=new Set();
   for(const e of candidates){
    // EUR national series cannot be safely matched to a monetary-union row without country evidence.
    const time=Date.parse(e.time),key=e.currency+'|'+time+'|'+basis(e.name,e.currency);
    if(seen.has(key))continue;seen.add(key);result.candidateUnique++;
    const period=typeof e.period==='string'&&/^\d{4}-\d{2}-01T/.test(e.period)?e.period.slice(0,7):null;
    const matched=ref.filter(x=>e.currency!=='EUR'&&x.currency===e.currency&&Date.parse(x.time)===time&&basis(x.title,x.currency)===basis(e.name,e.currency)&&(!period||!x.period||period===x.period));
    if(matched.length!==1){result.unmatchedOrAmbiguous++;continue;}
    if(typeof matched[0].forecast==='string'&&matched[0].forecast.trim())result.matchedAlready++;
    else{result.matchedMissing++;if(e.importance==='high')result.highMatchedMissing++;}
   }
   recovery=result;
  }catch(e){recovery={status:'unavailable',error:String(e.message).slice(0,150)};}
 }
 return {byCurrency,failures,recovery,totalForecasts:Object.values(byCurrency).reduce((n,r)=>n+r.forecasts,0),upcomingExactForecasts:Object.values(byCurrency).reduce((n,r)=>n+r.upcomingExactForecasts,0),scope:'medium/high, previous 24h and next seven days; no permission for downstream storage assumed'};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const result=await auditBiquote();
 console.log('BIQUOTE_FORECAST_AUDIT '+JSON.stringify(result));
 if(result.failures.length||!result.totalForecasts)process.exitCode=1;
}
