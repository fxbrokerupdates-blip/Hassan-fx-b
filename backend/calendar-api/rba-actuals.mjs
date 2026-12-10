// RBA-owned official cash-rate data. Attribution and no endorsement:
 // https://www.rba.gov.au/copyright/
const BASE='https://www.rba.gov.au';
export const RBA_RATES=BASE+'/statistics/cash-rate/';
export const RBA_DECISIONS=BASE+'/monetary-policy/int-rate-decisions/';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
function clean(s){return s.replace(/<!--[\s\S]*?-->/g,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&(?:ndash|mdash|#8211|#8212);/gi,'–').replace(/−/g,'-').replace(/\s+/g,' ').trim();}
function day(text){const m=/^(\d{1,2}) ([A-Za-z]+) (20\d{2})$/.exec(text);if(!m)return null;const ix=months.findIndex(x=>x===m[2]||x.slice(0,3)===m[2]);if(ix<0)return null;const s=m[3]+'-'+String(ix+1).padStart(2,'0')+'-'+m[1].padStart(2,'0');return Number.isFinite(Date.parse(s))&&new Date(s).toISOString().slice(0,10)===s?s:null;}
function statement(href){try{const u=new URL(href,BASE);return u.origin===BASE&&!u.search&&!u.hash&&!u.username&&!u.password&&/^\/media-releases\/20\d{2}\/mr-\d{2}-\d{2,3}\.html$/.test(u.pathname)?u.href:null;}catch{return null;}}
function readLinks(raw){return [...raw.replace(/<!--[\s\S]*?-->/g,'').matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)].map(m=>({url:statement(m[1]),label:clean(m[2])})).filter(m=>m.url);}
export function decisionDates(raw,year){
 if(typeof raw!=='string'||raw.length>2000000||!Number.isInteger(year)||year<2024||year>2030)throw Error('Invalid decision index');
 const text=clean(raw);
 if(!text.includes('Monetary Policy Decisions – '+year)||!/announcing the decision at 2\.30 pm after each Board meeting/i.test(text))throw Error('Missing official announcement timing');
 const dates=new Map();
 for(const link of readLinks(raw)){const date=day(link.label);if(!date||!date.startsWith(year+'-')||!new URL(link.url).pathname.startsWith('/media-releases/'+year+'/'))continue;if(dates.has(link.url)&&dates.get(link.url)!==date)throw Error('Conflicting decision dates');dates.set(link.url,date);}
 if(!dates.size||dates.size>15)throw Error('Invalid decision index size');return dates;
}
function sydneyTime(date){
 const t=Date.parse(date+'T14:30:00Z'),f=new Intl.DateTimeFormat('en-CA',{timeZone:'Australia/Sydney',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
 const candidates=[10,11].map(h=>new Date(t-h*3600000)).filter(d=>{const m=Object.fromEntries(f.formatToParts(d).map(x=>[x.type,x.value]));return [m.year,m.month,m.day].join('-')===date&&m.hour==='14'&&m.minute==='30';});
 if(candidates.length!==1)throw Error('Invalid Sydney publication time');return candidates[0].toISOString();
}
const pct=n=>Number(n).toFixed(2)+'%';
export function cashRateDecisions(raw,dates,now=new Date()){
 if(typeof raw!=='string'||raw.length>2000000)throw Error('Invalid rate table');
 const text=clean(raw);
 if(!/media release is issued at 2\.30\s*pm after each Monetary Policy Board meeting/i.test(text)||!/taking effect the following day/i.test(text))throw Error('Missing date convention');
 const tables=[...raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)].filter(m=>/Interest Rate Decisions/.test(clean(m[0]))&&/Effective Date/.test(clean(m[0]))&&/Cash rate target/.test(clean(m[0])));
 if(tables.length!==1)throw Error('Expected official cash rate table');
 const out=[],seen=new Set();
 for(const m of tables[0][0].matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)){
  const c=[...m[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(x=>({text:clean(x[2]),raw:x[2]}));
  if(c.length!==4)continue;
  const effective=day(c[0].text),links=readLinks(c[3].raw).filter(x=>x.label==='Statement');
  if(!effective||links.length!==1||!dates.has(links[0].url))continue;
  const url=links[0].url,date=dates.get(url);
  if(Date.parse(effective)-Date.parse(date)!==86400000)continue;
  if(!/^[+-]?\d{1,2}\.\d{2}$/.test(c[1].text)||!/^\d{1,2}\.\d{2}$/.test(c[2].text))throw Error('Invalid cash rate');
  const actual=Number(c[2].text),change=Number(c[1].text),previous=actual-change,utc=sydneyTime(date);
  if(actual<0||actual>25||previous<0||previous>25||Math.abs(change)>5||Date.parse(utc)>now.getTime())continue;
  if(seen.has(date))throw Error('Duplicate policy date');seen.add(date);
  const metric='Cash rate target';
  out.push({date,utc,reference:date,currency:'AUD',provider:'Reserve Bank of Australia',name:'RBA monetary policy decision',impact:'High',url,attribution:'Source: Reserve Bank of Australia '+date.slice(0,4),actual:{value:pct(actual),source:RBA_RATES,metric},previous:{value:pct(previous),source:RBA_RATES,metric,note:'Prior target calculated from the published percentage-point change'},cancelled:false,scheduleUnconfirmed:false});
 }
 if(!out.length)throw Error('No matched official rate decisions');return out.sort((a,b)=>a.date.localeCompare(b.date));
}
export function mergeRbaActuals(events,rows){const out=[...events];for(const row of rows){const {reference,...pub}=row;const matches=out.map((e,i)=>({e,i})).filter(({e})=>e.provider===row.provider&&e.name===row.name&&e.date===row.date);if(matches.length===1&&!matches[0].e.cancelled)out[matches[0].i]={...matches[0].e,...pub};else if(!matches.length)out.push(pub);}return out;}
export function archiveRba(rows,now=new Date()){return rows.flatMap(r=>['actual','previous'].map(value_kind=>({provider:r.provider,currency:'AUD',series_key:'rba-cash-rate-target',reference_period:r.reference,release_stage:'decision',released_at:r.utc,observed_at:now.toISOString(),value_kind,metric:'Cash rate target',value_text:r[value_kind].value,source_url:r.url,source_policy:'official_storage_authorized'})));}
