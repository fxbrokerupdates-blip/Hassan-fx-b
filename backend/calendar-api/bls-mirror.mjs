// The publishable key grants read-only access to an official BLS-only RLS mirror.
// No private archive, account data, third-party consensus, or privileged key is exposed.
const endpoint='https://uunqgrxixpbahftmdigc.supabase.co/rest/v1/fx_calendar_official_bls_history';
const publicKey="sb_publishable_u8FSxspJY4yyL0swCOpj0g_uL0xXpNe";
const series={
 'us-cpi-mom':['CPI','month on month','CPI-U all items, seasonally adjusted monthly change'],
 'us-cpi-yoy':['CPI','year on year','CPI-U all items, unadjusted annual change'],
 'us-core-cpi-mom':['Core CPI','month on month','CPI-U less food and energy, seasonally adjusted monthly change'],
 'us-core-cpi-yoy':['Core CPI','year on year','CPI-U less food and energy, unadjusted annual change']
};
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const local=new Intl.DateTimeFormat('en-CA',{timeZone:'America/New_York',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
export function validateBlsMirror(raw,now=new Date()){
 if(!Array.isArray(raw)||raw.length>1000)throw Error('Invalid BLS official mirror');
 const rows=[],keys=new Set();
 for(const r of raw){
  const def=series[r.series_key],stamp=Date.parse(r.released_at),observed=Date.parse(r.observed_at);
  if(!def||r.provider!=='BLS'||r.currency!=='USD'||r.release_stage!=='initial'||r.metric!==def[2]||!['actual','previous'].includes(r.value_kind)||!/^\d{4}-(0[1-9]|1[0-2])$/.test(r.reference_period)||typeof r.value_text!=='string'||!/^[+-]?\d+(?:\.\d+)?%$/.test(r.value_text)||Math.abs(parseFloat(r.value_text))>100||!Number.isFinite(stamp)||!Number.isFinite(observed)||stamp>now||observed<stamp||observed>now.getTime()+60000)throw Error('Invalid BLS mirror observation');
  const p=local.formatToParts(new Date(stamp)),get=k=>p.find(v=>v.type===k)?.value,date=[get('year'),get('month'),get('day')].join('-');
  if(get('hour')!=='08'||get('minute')!=='30'||r.source_url!=='https://www.bls.gov/news.release/archives/cpi_'+date.slice(5,7)+date.slice(8,10)+date.slice(0,4)+'.htm')throw Error('Incorrect BLS original release identity');
  const [y,m]=r.reference_period.split('-').map(Number),lag=(Number(date.slice(0,4))-y)*12+Number(date.slice(5,7))-m;if(lag<0||lag>3)throw Error('Invalid reference lag');
  const row={provider:'BLS',currency:'USD',series_key:r.series_key,reference_period:r.reference_period,release_stage:'initial',released_at:new Date(stamp).toISOString().replace('.000Z','Z'),observed_at:new Date(observed).toISOString(),value_kind:r.value_kind,metric:r.metric,value_text:r.value_text,source_url:r.source_url};
  const k=JSON.stringify([row.series_key,row.released_at,row.reference_period,row.value_kind,row.value_text,row.source_url]);if(keys.has(k))continue;keys.add(k);rows.push(row);
 }
 return rows;
}
export async function fetchBlsMirrorRows(now=new Date(),fetcher=fetch){
 const url=endpoint+'?select=provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url&order=released_at.desc&limit=1000';
 const res=await fetcher(url,{redirect:'error',signal:AbortSignal.timeout(8000),headers:{apikey:publicKey,Accept:'application/json'}});
 if(!res.ok)throw Error('BLS official mirror HTTP '+res.status);const raw=await res.text();if(raw.length>1000000)throw Error('BLS mirror exceeds bound');return validateBlsMirror(JSON.parse(raw),now);
}
export function blsMirrorEvents(rows){
 const groups=new Map(),conflicts=new Set();
 for(const r of rows){const [label,basis,metric]=series[r.series_key],key=[r.series_key,r.reference_period,r.released_at].join('|'),month=months[Number(r.reference_period.slice(5))-1];
  if(!groups.has(key))groups.set(key,{provider:'BLS',currency:'USD',name:label+' — '+month+' ('+basis+')',reference:r.reference_period,date:r.released_at.slice(0,10),utc:r.released_at,url:r.source_url,impact:'High',cancelled:false,scheduleUnconfirmed:false,attribution:'Source: U.S. Bureau of Labor Statistics (original publication)'});
  const e=groups.get(key);if(e[r.value_kind]&&e[r.value_kind].value!==r.value_text){conflicts.add(key+'|'+r.value_kind);delete e[r.value_kind];}
  if(!conflicts.has(key+'|'+r.value_kind)&&!e[r.value_kind])e[r.value_kind]={value:r.value_text,source:r.source_url,metric};
 }
 return [...groups.values()].filter(e=>e.actual);
}

const bocEndpoint='https://uunqgrxixpbahftmdigc.supabase.co/rest/v1/fx_calendar_official_boc_history';
const bocSource='https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/';
const bocMetric='Announced target for overnight rate';
export function validateBocMirror(raw,now=new Date()){
 if(!Array.isArray(raw)||raw.length>1000)throw Error('Invalid BOC official mirror');
 const rows=[],keys=new Set();
 for(const r of raw){
  const stamp=Date.parse(r.released_at),observed=Date.parse(r.observed_at);
  if(r.provider!=='Bank of Canada'||r.currency!=='CAD'||r.series_key!=='overnight-rate-target'||r.release_stage!=='decision'||r.metric!==bocMetric||!['actual','previous'].includes(r.value_kind)||r.source_url!==bocSource||typeof r.value_text!=='string'||!/^[+-]?\d+(?:\.\d+)?%$/.test(r.value_text)||Math.abs(parseFloat(r.value_text))>100||!Number.isFinite(stamp)||!Number.isFinite(observed)||stamp>now||observed<stamp||observed>now.getTime()+60000)throw Error('Invalid BOC observation');
  const p=local.formatToParts(new Date(stamp)),get=k=>p.find(v=>v.type===k)?.value,date=[get('year'),get('month'),get('day')].join('-');
  if(get('hour')!=='09'||get('minute')!=='45'||date!==r.reference_period)throw Error('Wrong BOC announcement date/time');
  const row={provider:'Bank of Canada',currency:'CAD',series_key:'overnight-rate-target',reference_period:date,release_stage:'decision',released_at:new Date(stamp).toISOString().replace('.000Z','Z'),observed_at:new Date(observed).toISOString(),value_kind:r.value_kind,metric:bocMetric,value_text:r.value_text,source_url:bocSource};
  const k=[row.reference_period,row.value_kind,row.value_text].join('|');if(keys.has(k))continue;keys.add(k);rows.push(row);
 }
 return rows;
}
export async function fetchBocMirrorRows(now=new Date(),fetcher=fetch){
 const url=bocEndpoint+'?select=provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url&order=released_at.desc&limit=1000';
 const res=await fetcher(url,{redirect:'error',signal:AbortSignal.timeout(8000),headers:{apikey:publicKey,Accept:'application/json'}});
 if(!res.ok)throw Error('BOC official mirror HTTP '+res.status);const raw=await res.text();if(raw.length>1000000)throw Error('BOC mirror exceeds bound');return validateBocMirror(JSON.parse(raw),now);
}
export function bocMirrorEvents(rows){
 const groups=new Map(),conflicts=new Set();
 for(const r of rows){const key=r.reference_period;if(!groups.has(key))groups.set(key,{date:key,reference:key});const e=groups.get(key);
  if(e[r.value_kind]&&e[r.value_kind].value!==r.value_text){conflicts.add(key+'|'+r.value_kind);delete e[r.value_kind];}
  if(!conflicts.has(key+'|'+r.value_kind)&&!e[r.value_kind])e[r.value_kind]={value:r.value_text,source:r.source_url,metric:bocMetric};
 }
 return [...groups.values()].filter(e=>e.actual);
}
