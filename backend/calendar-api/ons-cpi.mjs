// ONS aggregate CPI data, licensed under Open Government Licence v3.0.
// https://www.ons.gov.uk/help/terms-conditions
const BASE='https://www.ons.gov.uk';
const prefix='/economy/inflationandpriceindices/bulletins/consumerpriceinflation/';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
export const ONS_CREDIT='ONS: Adapted from data from the Office for National Statistics licensed under the Open Government Licence v.3.0';
function clean(raw){return raw.replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&amp;/gi,'&').replace(/−/g,'-').replace(/\s+/g,' ').trim();}
function safe(raw){const u=new URL(raw,BASE);if(u.origin!==BASE||u.username||u.password||u.search||u.hash||!u.pathname.startsWith(prefix)||!/^([a-z]+)[0-9]{4}$/.test(u.pathname.slice(prefix.length)))throw Error('Invalid bulletin source');return u.href;}
export function cpiReference(name){const m=/^Consumer price inflation, UK:\s+([A-Za-z]+) (\d{4})$/i.exec(name||'');if(!m)return null;const ix=months.findIndex(x=>x.toLowerCase()===m[1].toLowerCase());return ix<0?null:{month:months[ix],period:m[2]+'-'+String(ix+1).padStart(2,'0'),prior:ix===0?(Number(m[2])-1)+'-12':m[2]+'-'+String(ix).padStart(2,'0'),slug:months[ix].toLowerCase()+m[2]};}
export function bulletinLink(raw,release){const ref=cpiReference(release.name);if(!ref||typeof raw!=='string'||raw.length>2000000)throw Error('Invalid release page');const links=new Set();for(const m of raw.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/gi)){try{const url=safe(m[1]);if(new URL(url).pathname===prefix+ref.slug)links.add(url);}catch{}}if(links.size!==1)throw Error('Expected exact ONS bulletin');return [...links][0];}
const rate=s=>{if(!/^-?\d{1,3}(?:\.\d{1,3})?$/.test(s)||Math.abs(Number(s))>100)throw Error('Invalid rate');return Number(s).toFixed(1)+'%';};
export function parseCpiBulletin(raw,source,release,now=new Date()){
 const url=safe(source),ref=cpiReference(release.name);
 if(!ref||new URL(url).pathname!==prefix+ref.slug||release.provider!=='ONS'||release.currency!=='GBP'||release.cancelled||!release.utc||!Number.isFinite(Date.parse(release.utc))||Date.parse(release.utc)>now.getTime()||typeof raw!=='string'||raw.length>2000000)throw Error('Wrong publication identity');
 const text=clean(raw.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' '));
 const dates=[...text.matchAll(/Release date:\s*(\d{1,2}) ([A-Za-z]+) (\d{4})/gi)];
 if(dates.length!==1)throw Error('Ambiguous bulletin date');
 const [,day,month,year]=dates[0],mi=months.indexOf(month);
 if(mi<0||year+'-'+String(mi+1).padStart(2,'0')+'-'+day.padStart(2,'0')!==release.date)throw Error('Bulletin date differs from official calendar');
 const tables=[...raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)].filter(m=>/Table 1:\s*CPIH, OOH component and CPI index values, and annual and monthly rates/i.test(clean(m[0])));
 if(tables.length!==1)throw Error('Missing CPI rate table');
 const cells=[...tables[0][0].matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)].map(m=>[...m[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(x=>clean(x[2])));
 const head=cells.find(r=>r.length===10&&/^CPIH 12-\s*month rate \(%\)$/.test(r[3])&&/^CPIH 1-\s*month rate \(%\)$/.test(r[4])&&/^CPI 12-\s*month rate \(%\)$/.test(r[6])&&/^CPI 1-\s*month rate \(%\)$/.test(r[7]));
 if(!head)throw Error('Rate table columns changed');
 const found=new Map();let yr=null;
 for(const c of cells){if(c.length!==10||!c[1])continue;if(/^\d{4}$/.test(c[0]))yr=c[0];const m=months.findIndex(x=>x.slice(0,3).toLowerCase()===c[1].toLowerCase());if(yr&&m>=0){const k=yr+'-'+String(m+1).padStart(2,'0');if(found.has(k))throw Error('Duplicate period');found.set(k,c);}}
 const row=found.get(ref.period),prev=found.get(ref.prior);if(!row||!prev)throw Error('Requested and prior period missing');
 const out=[];
 const add=(key,label,basis,impact,value,previous)=>{const metric=label+', '+basis;out.push({series_key:key,reference:ref.period,name:label+' — '+ref.month+' ('+basis+')',date:release.date,utc:release.utc,currency:'GBP',provider:'ONS',url,impact,attribution:ONS_CREDIT,actual:{value,source:url,metric},...(previous===undefined?{}:{previous:{value:previous,source:url,metric,note:'Previous period as reported in this bulletin'}})});};
 add('uk-cpih-yoy','CPIH','year on year','Medium',rate(row[3]),rate(prev[3]));
 add('uk-cpih-mom','CPIH','month on month','Medium',rate(row[4]),rate(prev[4]));
 add('uk-cpi-yoy','CPI','year on year','High',rate(row[6]),rate(prev[6]));
 add('uk-cpi-mom','CPI','month on month','High',rate(row[7]),rate(prev[7]));
 const core=new RegExp('Core CPI \\(CPI excluding energy, food, alcohol, and tobacco\\) (?:rose|fell) by (\\d+(?:\\.\\d+)?)% in the 12 months to '+ref.month+' '+ref.period.slice(0,4),'i').exec(text);
 if(core){const sign=/Core CPI \(CPI excluding energy, food, alcohol, and tobacco\) fell by/i.test(text)?'-':'';add('uk-core-cpi-yoy','Core CPI','year on year','High',rate(sign+core[1]));}
 return out;
}
export function mergeOnsCpi(events,rows){const result=[...events];for(const row of rows){const {series_key,reference,...pub}=row;const match=result.map((e,i)=>({e,i})).filter(({e})=>e.provider==='ONS'&&e.currency==='GBP'&&e.name===row.name&&Date.parse(e.utc)===Date.parse(row.utc));if(match.length===1&&!match[0].e.cancelled)result[match[0].i]={...match[0].e,...pub,scheduleUnconfirmed:false};else if(!match.length)result.push({...pub,cancelled:false,scheduleUnconfirmed:false});}return result;}
export function archiveOnsCpi(rows,now=new Date()){return rows.flatMap(r=>['actual','previous'].filter(k=>r[k]).map(k=>({provider:'ONS',currency:'GBP',series_key:r.series_key,reference_period:r.reference,release_stage:'initial',released_at:r.utc,observed_at:now.toISOString(),value_kind:k,metric:r[k].metric,value_text:r[k].value,source_url:r.url,source_policy:'official_storage_authorized'})));}
