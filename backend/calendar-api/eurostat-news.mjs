// Eurostat-owned published aggregate statistics, adapted under CC BY 4.0.
// https://ec.europa.eu/eurostat/help/copyright-notice
export const EUROSTAT_NEWS='https://ec.europa.eu/eurostat/news/euro-indicators';
export const EUROSTAT_CREDIT='Source: Eurostat (release schedule, adapted; CC BY 4.0)';
const BASE='https://ec.europa.eu';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const quarters=['first','second','third','fourth'];
const number='(\\d{1,3}(?:\\.\\d+)?)',month='('+months.join('|')+')';
function clean(s){return s.replace(/<!--[\s\S]*?-->/g,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&(?:euro|#8364);/gi,'€').replace(/&amp;/gi,'&').replace(/−/g,'-').replace(/\s+/g,' ').trim();}
function dateFor(day,mon,year){const ix=months.indexOf(mon);if(ix<0)return null;const s=year+'-'+String(ix+1).padStart(2,'0')+'-'+String(day).padStart(2,'0');return Number.isFinite(Date.parse(s))&&new Date(s).toISOString().slice(0,10)===s?s:null;}
function source(raw,date){
 try{const u=new URL(raw,BASE),code=u.searchParams.get('code'),stamp=date.slice(8,10)+date.slice(5,7)+date.slice(0,4);if(u.origin!==BASE||u.pathname!=='/eurostat/product'||u.hash||u.username||u.password||[...u.searchParams.keys()].length!==1||!new RegExp('^\\d+-'+stamp+'-ap$').test(code||''))return null;return u.href;}catch{return null;}
}
function publicationTime(date){
 // Euro-indicator release policy specifies 11:00 CET; the current release calendar uses Europe/Luxembourg.
 // In summer, use date-only unless a release-specific time has been independently recovered.
 const t=new Date(date+'T10:00:00Z'),f=new Intl.DateTimeFormat('en-GB',{timeZone:'Europe/Luxembourg',hour:'2-digit',minute:'2-digit',hour12:false});
 return f.format(t)==='11:00'?t.toISOString():null;
}
function pct(word,raw){const n=Number(raw);if(!Number.isFinite(n)||n>200)throw Error('Invalid value');return (/decreased|fell|fall|down|lower/i.test(word)?-n:n).toFixed(1)+'%';}
function reference(mon,year){const i=months.indexOf(mon);return i<0?null:year+'-'+String(i+1).padStart(2,'0');}
export function parseEurostatNews(raw,now=new Date()){
 if(typeof raw!=='string'||raw.length>2000000)throw Error('Invalid Eurostat listing');
 const cards=[...raw.matchAll(/<article\b[^>]*>[\s\S]*?<\/article>/gi)];
 if(!cards.length||cards.length>50)throw Error('Unrecognized Eurostat news listing');
 const rows=[],seen=new Set();
 for(const card of cards){
  const h=card[0],text=clean(h);
  if(!/^Euro indicators\b/.test(text))continue;
  const published=/\bPUBLISHED:\s*(\d{1,2}) ([A-Za-z]+) (20\d{2})\b/.exec(text);
  if(!published)continue;
  const date=dateFor(published[1],published[2],published[3]);if(!date||date>now.toISOString().slice(0,10))continue;
  const links=new Set([...h.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/gi)].map(m=>source(m[1].replace(/&amp;/g,'&'),date)).filter(Boolean));
  if(links.size!==1)continue;
  const url=[...links][0],d=/<div\b[^>]*class=["'][^"']*\becl-content-block__description\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/i.exec(h);
  if(!d)continue;
  const desc=clean(d[1]),utc=publicationTime(date);
  if(utc&&Date.parse(utc)>now.getTime())continue;
  const add=(series,label,period,stage,basis,actual,previous,impact='High')=>{
   if(!period||!actual)return;const key=[series,period,stage,date].join('|');if(seen.has(key))return;seen.add(key);
   const metric=label+', '+basis,short=period.includes('-Q')?period.slice(-2):months[Number(period.slice(5,7))-1];
   rows.push({series_key:series,reference:period,release_stage:stage,date,utc,currency:'EUR',country:'Euro area',provider:'Eurostat',name:label+' — '+short+(stage==='advance'?' flash':stage==='final'?' final':'')+' ('+basis+')',impact,url,attribution:EUROSTAT_CREDIT,actual:{value:actual,source:url,metric},...(previous===undefined?{}:{previous:{value:previous,source:url,metric,note:'Prior period as reported by Eurostat'}}),scheduleUnconfirmed:false,cancelled:false});
  };
  let m;
  m=new RegExp('^Euro area annual inflation is expected to be '+number+'% in '+month+' (20\\d{2}), (up|down) from '+number+'% in '+month+' according to a flash estimate from Eurostat','i').exec(desc);
  if(m){add('ea-hicp-yoy','Euro area HICP',reference(m[2],m[3]),'advance','year on year',pct('up',m[1]),pct('up',m[5]));continue;}
  m=new RegExp('^The euro area annual inflation rate was '+number+'% in '+month+' (20\\d{2}), (up|down) from '+number+'% in '+month,'i').exec(desc);
  if(m){add('ea-hicp-yoy','Euro area HICP',reference(m[2],m[3]),'final','year on year',pct('up',m[1]),pct('up',m[5]));continue;}
  m=new RegExp('^In '+month+' (20\\d{2}), the euro area seasonally adjusted unemployment rate was '+number+'%, (?:up|down) from '+number+'% in '+month+' (20\\d{2})','i').exec(desc);
  if(m){add('ea-unemployment-rate','Euro area unemployment rate',reference(m[1],m[2]),'initial','seasonally adjusted',pct('up',m[3]),pct('up',m[4]));continue;}
  m=new RegExp('^In the ('+quarters.join('|')+') quarter of (20\\d{2}), seasonally adjusted GDP (increased|decreased) by '+number+'% in the euro area and by '+number+'% in the EU, compared with the previous quarter, according to (a flash estimate|an estimate) published by Eurostat','i').exec(desc);
  if(m){add('ea-gdp-qoq','Euro area GDP',m[2]+'-Q'+(quarters.indexOf(m[1])+1),m[6].startsWith('a flash')?'advance':'final','quarter on quarter',pct(m[3],m[4]));continue;}
  const variants=[
   ['seasonally adjusted retail trade volume','ea-retail-volume-mom','Euro area retail sales volume','High'],
   ['industrial producer prices','ea-ppi-mom','Euro area industrial producer prices','Medium'],
   ['seasonally adjusted industrial production','ea-industrial-production-mom','Euro area industrial production','High'],
   ['seasonally adjusted services production','ea-services-production-mom','Euro area services production','Medium'],
   ['seasonally adjusted production in construction','ea-construction-production-mom','Euro area construction production','Low']
  ];
  for(const [word,key,label,impact] of variants){
   m=new RegExp('^In '+month+' (20\\d{2}), compared with '+month+' (20\\d{2}), (?:the )?'+word+' (increased|decreased|rose|fell) by '+number+'% in (?:both )?the euro area (?:and|according to)','i').exec(desc);
   if(!m)continue;const ref=reference(m[1],m[2]),prior=reference(m[3],m[4]);
   if(!ref||!prior||new Date(ref+'-01T00:00:00Z').getTime()!==Date.UTC(Number(prior.slice(0,4)),Number(prior.slice(5,7)),1))continue;
   add(key,label,ref,'initial','month on month',pct(m[5],m[6]),undefined,impact);break;
  }
 }
 if(!rows.length)throw Error('No original Eurostat release measures recovered');
 return rows;
}
export function mergeEurostatNews(events,rows){
 const out=[...events];for(const r of rows){const {series_key,reference,release_stage,...pub}=r;const match=out.map((e,i)=>({e,i})).filter(({e})=>e.provider==='Eurostat'&&e.currency==='EUR'&&e.date===r.date&&e.name===r.name);if(match.length===1&&!match[0].e.cancelled)out[match[0].i]={...match[0].e,...pub};else if(!match.length)out.push(pub);}
 return out;
}
export function archiveEurostat(rows,now=new Date()){return rows.filter(r=>r.utc).flatMap(r=>['actual','previous'].filter(k=>r[k]).map(value_kind=>({provider:'Eurostat',currency:'EUR',series_key:r.series_key,reference_period:r.reference,release_stage:r.release_stage,released_at:r.utc,observed_at:now.toISOString(),value_kind,metric:r[value_kind].metric,value_text:r[value_kind].value,source_url:r.url,source_policy:'official_storage_authorized'})));}
