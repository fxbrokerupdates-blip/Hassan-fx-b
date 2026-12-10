// Official-only ingestion adapter. Does not write to a database or persist consensus.
export const PUBLIC_API='https://fx-broker-calendar-api.vercel.app/api/calendar/public';
const originByProvider={'BEA':'https://www.bea.gov','Bank of Canada':'https://www.bankofcanada.ca'};
const metrics={'BEA':'Real GDP, seasonally adjusted annual rate','Bank of Canada':'Announced target for overnight rate'};
function safeSource(provider,source){try{const u=new URL(source);return u.origin===originByProvider[provider]&&u.protocol==='https:'&&!u.username&&!u.password&&!u.search&&!u.hash&&u.href.length<=1000?u.href:null;}catch{return null;}}
function identity(e){if(e.provider==='BEA'&&e.currency==='USD'&&e.actual?.metric===metrics.BEA){const m=/^GDP — Q([1-4]) (advance|second|third) estimate$/.exec(e.name);const yr=e.actual.source?.match(/^https:\/\/www\.bea\.gov\/news\/(\d{4})\/[^/]+$/)?.[1];const q=e.actual.source?.match(/([1-4])(?:st|nd|rd|th)-quarter-(\d{4})(?:-|$)/);if(m&&yr&&q&&q[1]===m[1])return {series_key:'real-gdp-saar',reference_period:q[2]+'-Q'+q[1],release_stage:m[2]};}if(e.provider==='Bank of Canada'&&e.currency==='CAD'&&e.name==='Bank of Canada interest rate announcement'&&e.actual?.metric===metrics['Bank of Canada'])return {series_key:'overnight-rate-target',reference_period:e.date,release_stage:'decision'};return null;}
export function prepareOfficialObservations(data,now=new Date()){
 if(data?.schema!==1||!Array.isArray(data.events)||data.events.length>1000||!Number.isFinite(Date.parse(data.generatedAt))||Math.abs(now-Date.parse(data.generatedAt))>1800000)throw Error('Invalid or stale calendar response');
 const rows=[],keys=new Set();
 for(const e of data.events){if(!e||!originByProvider[e.provider]||e.cancelled||e.secondary||e.scheduleUnconfirmed||!e.utc||!Number.isFinite(Date.parse(e.utc))||Date.parse(e.utc)>now.getTime()||! /^\d{4}-\d{2}-\d{2}$/.test(e.date))continue;
  const health=data.sourceHealth?.[e.provider==='BEA'?'BEA-GDP':'BOC-Policy'];if(health?.status!=='success'||!Number.isFinite(Date.parse(health.lastSuccess))||Math.abs(now-Date.parse(health.lastSuccess))>7200000)continue;
  const id=identity(e);if(!id)continue;
  for(const [field,kind] of [['actual','actual'],['previous','previous'],['revisedPrevious','revised_previous']]){
   const v=e[field];if(!v||typeof v.value!=='string'||! /^[-+]?\d+(?:\.\d+)?%(?: annualized)?$/.test(v.value)||v.value.length>100||v.metric&&v.metric!==metrics[e.provider])continue;
   const source=safeSource(e.provider,v.source);if(!source)continue;
   // Source terms approval must be checked before assigning source_policy or inserting.
   const row={provider:e.provider,currency:e.currency,...id,released_at:new Date(e.utc).toISOString(),observed_at:now.toISOString(),value_kind:kind,metric:metrics[e.provider],value_text:v.value,source_url:source};
   const key=JSON.stringify(Object.entries(row).filter(([k])=>k!=='observed_at'));if(keys.has(key))continue;keys.add(key);rows.push(row);
  }
 }
 return rows;
}
export async function probeOfficialCollection(fetcher=fetch,now=new Date()){
 const r=await fetcher(PUBLIC_API,{redirect:'error',signal:AbortSignal.timeout(25000),headers:{Accept:'application/json','User-Agent':'FXBrokerUpdates official history readiness probe'}});
 if(!r.ok)throw Error('Calendar API HTTP '+r.status);const raw=await r.text();if(raw.length>2000000)throw Error('Response exceeds bound');const data=JSON.parse(raw);const rows=prepareOfficialObservations(data,now);return {rows,health:data.sourceHealth};
}
