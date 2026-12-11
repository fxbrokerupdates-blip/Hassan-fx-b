// Limited commercial application display, not an API reseller or archive.
// https://narwhalapi.com/compare/investing-com-alternatives and /terms:
// commercial calendar use with linked attribution; omit separately marked material.
import {NARWHAL_URL} from './narwhal-private-probe.mjs';
export const source='https://narwhalapi.com/api/economic-calendar';
const country={USA:'USD',EMU:'EUR',DEU:'EUR',FRA:'EUR',ITA:'EUR',ESP:'EUR',NLD:'EUR',BEL:'EUR',AUT:'EUR',IRL:'EUR',PRT:'EUR',FIN:'EUR',GRC:'EUR',GBR:'GBP',JPN:'JPY',CAN:'CAD',AUS:'AUD',NZL:'NZD',CHE:'CHF',CHN:'CNY'};
const basis={month_over_month:'MoM',year_over_year:'YoY',quarter_over_quarter:'QoQ',three_month_on_three_month:'3m/3m',change:'Change'};
const clean=s=>typeof s==='string'&&s.length<=160&&!/[\u0000-\u001f]/.test(s)&&s.trim();
const title=s=>s.replace(/_/g,' ').replace(/\b\w/g,c=>c.toUpperCase()).replace(/\bCpi\b/g,'CPI').replace(/\bGdp\b/g,'GDP').replace(/\bPpi\b/g,'PPI').replace(/\bPmi\b/g,'PMI').replace(/\bMom\b/g,'MoM').replace(/\bYoy\b/g,'YoY').replace(/\bQoq\b/g,'QoQ');
function formatted(v){
 if(typeof v.consensus!=='string'||!/^[-+]?\d{1,18}(?:\.\d{1,12})?$/.test(v.consensus))return null;
 if(v.unit==='percent')return v.consensus+'%';
 if(v.unit==='thousands')return v.consensus+'K';
 if(['index','ratio','balance'].includes(v.unit))return v.consensus;
 if(v.unit==='currency'&&/^[A-Z]{3}$/.test(v.currency||'')&&['units','thousands','millions','hundred_millions','billions'].includes(v.scale))return v.consensus+' '+v.currency+' '+v.scale.replace(/_/g,' ');
 return null;
}
export function displayRows(releases,now){
 if(!Array.isArray(releases)||releases.length>100)throw Error('Invalid page');
 const out=new Map(),duplicates=new Set();
 for(const r of releases){
  if(!r||!Object.hasOwn(country,r.country)||!clean(r.name)||!/^[-a-f0-9]{36}$/i.test(r.release_id||'')||r.notice!=null||r.license!=null||r.licence!=null||r.status==='cancelled'||r.date_basis==='indicative'||!['high','medium','low'].includes(r.importance)||!Array.isArray(r.values)||r.values.length>80)continue;
  const t=Date.parse(r.at);if(!Number.isFinite(t)||t<now-3*86400000||t>now+11*86400000)continue;
  const utc=new Date(t).toISOString();
  for(const v of r.values){
   if(!v||!clean(v.measure)||v.notice!=null||v.license!=null||v.licence!=null||v.third_party===true||v.restricted===true)continue;
   const value=formatted(v);if(value===null)continue;
   const period=clean(v.period)||clean(r.period)||undefined;
   let name=title(v.measure);const b=basis[v.transformation];
   if(b&&!name.toLowerCase().endsWith(b.toLowerCase()))name+=' '+b;
   if(v.annualized===true)name+=' Annualized';if(v.not_seasonally_adjusted===true)name+=' NSA';
   if(v.index_base&&clean(v.index_base))name+=' ('+v.index_base+')';
   if(v.unit==='currency')name+=' ('+v.currency+' '+v.scale.replace(/_/g,' ')+')';
   if(r.country!=='EMU'&&country[r.country]==='EUR')name=r.country+' '+name;
   const id='narwhal:'+JSON.stringify([r.release_id,v.measure,v.unit,period,v.transformation,v.annualized===true,v.not_seasonally_adjusted===true,v.currency,v.scale,v.index_base]);
   if(out.has(id)){duplicates.add(id);continue}
   out.set(id,{id,date:utc.slice(0,10),utc,country:r.country,currency:country[r.country],name,period,impact:r.importance[0].toUpperCase()+r.importance.slice(1),provider:'Narwhal',url:source,forecast:{value,source},secondary:true,scheduleUnconfirmed:false});
  }
 }
 return [...out.values()].filter(r=>!duplicates.has(r.id));
}
export async function acquire({key,now=Date.now(),fetcher=fetch}){
 if(!key)return {status:'missing_credentials',rows:[],calls:0};
 const base=new URL(NARWHAL_URL);for(const c of Object.keys(country))base.searchParams.append('countries',c);
 const day=n=>new Date(now+n*86400000).toISOString().slice(0,10);
 base.searchParams.set('start_date',day(-2));base.searchParams.set('end_date',day(10));base.searchParams.set('limit','100');
 let cursor=null,calls=0,status='success';const rows=new Map(),cursors=new Set(),conflicts=new Set();
 for(let i=0;i<4;i++){
  const u=new URL(base);if(cursor)u.searchParams.set('cursor',cursor);
  calls++;const res=await fetcher(u,{redirect:'error',signal:AbortSignal.timeout(7000),headers:{Authorization:'Bearer '+key,Accept:'application/json'}});
  if(!res.ok){status='http_'+res.status;break;}
  const raw=await res.text();if(raw.length>3000000)throw Error('Response too large');const data=JSON.parse(raw);
  for(const row of displayRows(data.releases,now)){
   if(conflicts.has(row.id))continue;
   const previous=rows.get(row.id);
   if(previous&&(previous.forecast.value!==row.forecast.value||previous.utc!==row.utc||previous.currency!==row.currency)){
    rows.delete(row.id);conflicts.add(row.id);continue;
   }
   if(!previous)rows.set(row.id,row);
  }
  cursor=data.next_cursor;if(!cursor)break;
  if(typeof cursor!=='string'||cursor.length>4096||cursors.has(cursor))throw Error('Invalid cursor');cursors.add(cursor);
  if(i===3)status='partial';
 }
 const accepted=['success','partial'].includes(status)?[...rows.values()]:[];
 const byCurrency=Object.fromEntries([...new Set(Object.values(country))].map(c=>[c,0]));
 for(const row of accepted)byCurrency[row.currency]++;
 return {status,rows:accepted,calls,diagnostics:{pagesAttempted:calls,pageLimitReached:status==='partial',conflictingMeasures:conflicts.size,byCurrency}};
}
