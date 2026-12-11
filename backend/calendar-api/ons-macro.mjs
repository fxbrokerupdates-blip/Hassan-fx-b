import {ONS_CREDIT} from './ons-cpi.mjs';
const base='https://www.ons.gov.uk';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const configs={
 monthly:{name:/^GDP monthly estimate, UK: ([A-Za-z]+) (\d{4})$/i,path:'/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/'},
 retail:{name:/^Retail sales, Great Britain: ([A-Za-z]+) (\d{4})$/i,path:'/businessindustryandtrade/retailindustry/bulletins/retailsales/'},
 quarterly:{name:/^GDP first quarterly estimate, UK: ([A-Za-z]+) to ([A-Za-z]+) (\d{4})$/i,path:'/economy/grossdomesticproductgdp/bulletins/gdpfirstquarterlyestimateuk/'}
};
const n='(\\d{1,3}(?:\\.\\d+)?)';
const sign=(word,value)=>{const v=Number(value);if(!Number.isFinite(v)||v>100)throw Error('Rate invalid');return (/(fell|fall|decreased|decline|contracted)/i.test(word)?-v:v).toFixed(1)+'%';};
function clean(raw){return raw.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&amp;/gi,'&').replace(/\s+/g,' ').trim();}
export function onsMacroIdentity(release){
 for(const [kind,c] of Object.entries(configs)){
  const m=c.name.exec(release?.name||'');if(!m)continue;
  if(kind==='quarterly'){
   const a=months.indexOf(m[1]),z=months.indexOf(m[2]);if(a<0||a%3!==0||z!==a+2)continue;
   return {kind,period:m[3]+'-Q'+(a/3+1),year:m[3],q:a/3+1,path:c.path+m[1].toLowerCase()+'to'+m[2].toLowerCase()+m[3],label:'Q'+(a/3+1),stage:'initial'};
  }
  const ix=months.indexOf(m[1]);if(ix<0)continue;
  return {kind,period:m[2]+'-'+String(ix+1).padStart(2,'0'),year:m[2],month:m[1],priorMonth:months[(ix+11)%12],priorYear:String(Number(m[2])-(ix===0?1:0)),path:c.path+m[1].toLowerCase()+m[2],label:m[1],stage:'initial'};
 }
 return null;
}
export function macroBulletinLink(raw,release){
 const x=onsMacroIdentity(release);if(!x||typeof raw!=='string'||raw.length>2000000)throw Error('Invalid release index');
 const links=new Set();for(const m of raw.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/gi)){try{const u=new URL(m[1],base);if(u.origin===base&&u.pathname===x.path&&!u.search&&!u.hash&&!u.username&&!u.password)links.add(u.href);}catch{}}
 if(links.size!==1)throw Error('Missing exact bulletin');return [...links][0];
}
export function parseOnsMacro(raw,url,release,now=new Date()){
 const x=onsMacroIdentity(release),u=new URL(url);if(!x||u.origin!==base||u.pathname!==x.path||u.search||u.hash||release.provider!=='ONS'||release.currency!=='GBP'||release.cancelled||!release.utc||!Number.isFinite(Date.parse(release.utc))||Date.parse(release.utc)>now.getTime()||typeof raw!=='string'||raw.length>2000000)throw Error('Invalid bulletin identity');
 const txt=clean(raw),d=[...txt.matchAll(/Release date:\s*(\d{1,2}) ([A-Za-z]+) (\d{4})/gi)];
 if(d.length!==1)throw Error('Publication date ambiguous');
 const mi=months.indexOf(d[0][2]);if(mi<0||d[0][3]+'-'+String(mi+1).padStart(2,'0')+'-'+d[0][1].padStart(2,'0')!==release.date)throw Error('Publication date mismatch');
 const head=/(?:1\. (?:Main points|Overview))\s+([\s\S]*?)Back to table of contents/i.exec(txt);if(!head)throw Error('Original summary absent');
 const summary=head[1],rows=[];
 const value=(value,metric,note)=>({value,source:url,metric,...(note?{note}:{})});
 const add=(key,label,basis,actual,previous,revised)=>{
  const metric=label+', '+basis;
  rows.push({series_key:key,reference:x.period,release_stage:x.stage,currency:'GBP',provider:'ONS',date:release.date,utc:release.utc,name:label+' — '+x.label+' ('+basis+')',impact:'High',url,attribution:ONS_CREDIT,actual:value(actual,metric),...(previous!==undefined?{previous:value(previous,metric,revised!==undefined?'Original prior figure explicitly identified by publisher':'Prior figure as reported in current bulletin')}:{}),...(revised!==undefined?{revisedPrevious:value(revised,metric,'Revised prior-period reading explicitly reported by publisher')}:{})});
 };
 if(x.kind==='monthly'){
  const m=new RegExp('Monthly GDP (grew|fell|decreased|increased|showed no growth|saw no growth)(?: by '+n+'%)? in '+x.month+' '+x.year+'[,;\\.]','i').exec(summary);
  if(!m||(!m[2]&&!/no growth/i.test(m[1])))throw Error('Exact monthly GDP not found');
  const tail=summary.slice(m.index+m[0].length,m.index+m[0].length+360);
  const prior=new RegExp('(?:after|following)\\s+(?:showing no growth|(?:a )?(?:growth|fall|rise|increase|decline) of '+n+'%) in '+x.priorMonth+' '+x.priorYear+'(?: \\(revised (?:down|up) from (?:a )?'+n+'% (growth|fall|rise|increase|decline) in our previous publication\\))?','i').exec(tail);
  let p,r;
  if(prior){const current=prior[1]===undefined?'0.0%':sign(prior[0].split(' in ')[0],prior[1]);if(prior[2]!==undefined){p=sign(prior[3],prior[2]);r=current;}else p=current;}
  if(!prior){const follow=new RegExp('(?:this follows|following) (?:a )?'+n+'% (growth|fall|rise|increase|decline) in '+x.priorMonth+' '+x.priorYear+'(?=[,;.]| and |$)','i').exec(tail);const zero=new RegExp('(?:this follows|following) (?:no growth|zero growth) in '+x.priorMonth+' '+x.priorYear+'(?=[,;.]| and |$)','i').exec(tail);if(follow)p=sign(follow[2],follow[1]);else if(zero)p='0.0%';}
  add('uk-gdp-mom','GDP','month on month',m[2]===undefined?'0.0%':sign(m[1],m[2]),p,r);
  const annual=new RegExp('Compared with the same month a year ago, GDP (?:in '+x.month+' '+x.year+' is estimated to be '+n+'% (higher|lower) than '+x.month+' '+(Number(x.year)-1)+'|is estimated to be '+n+'% (higher|lower) in '+x.month+' '+x.year+')[.\\s]','i').exec(txt);
  if(annual)add('uk-gdp-monthly-yoy','GDP','year on year',sign((annual[2]||annual[4])==='lower'?'fall':'rise',annual[1]||annual[3]));

  // Additional measures require explicit matching reference windows, not inferred values.
  const fig=new RegExp('Real GDP (grew|fell|increased|decreased) by '+n+'% in the three months to '+x.month+' '+x.year+'(?:, following (?:a )?(growth|fall|increase|decline) of '+n+'% in the three months to '+x.priorMonth+' '+x.priorYear+')?','i').exec(txt);
  if(fig)add('uk-gdp-3m3m','GDP','three months on three months',sign(fig[1],fig[2]),fig[4]!==undefined?sign(fig[3],fig[4]):undefined);
  const monthSectors=new RegExp('There was (?:a )?(growth|increase) of '+n+'% in production and '+n+'% in construction in '+x.month+' '+x.year+'[;,\\.]','i').exec(summary);
  if(monthSectors){
   add('uk-industrial-production-mom','Industrial production','month on month',sign('growth',monthSectors[2]));
   add('uk-construction-output-mom','Construction output','month on month',sign('growth',monthSectors[3]));
  }
 }else if(x.kind==='retail'){
  const m=new RegExp('Retail sales volumes (?:are estimated to have )?(risen|fallen|increased|decreased) by '+n+'% in '+x.month+' '+x.year+'\\.','i').exec(summary);
  if(!m)throw Error('Exact retail volume not found');
  const prior=new RegExp('This follows a (fall|rise|increase|decline) of '+n+'% in '+x.priorMonth+' '+x.priorYear+'(?: \\(revised (?:down|up) from a '+n+'% (fall|rise|increase|decline) in our previous bulletin\\))?','i').exec(summary.slice(m.index+m[0].length));
  let p,r;if(prior){const v=sign(prior[1],prior[2]);if(prior[3]!==undefined){p=sign(prior[4],prior[3]);r=v;}else p=v;}
  add('uk-retail-volume-mom','Retail sales volume','month on month',sign(m[1],m[2]),p,r);
  // YoY is extracted from the separately scoped monthly section, not the three-month comparison.
  const prevYear=Number(x.year)-1,section=new RegExp('In '+x.month+' '+x.year+', sales volumes:\\s*(?:rose|fell) by '+n+'% over the month[^:]{0,160}?(rose|fell) by '+n+'% compared with '+x.month+' '+prevYear,'i').exec(txt);
  if(section)add('uk-retail-volume-yoy','Retail sales volume','year on year',sign(section[2],section[3]));
 }else{
  const q=new RegExp('UK real gross domestic product \\(GDP\\) is estimated to have (increased|decreased|fallen|risen) by '+n+'% in Quarter '+x.q+' \\([^)]*\\) '+x.year,'i').exec(summary);
  if(!q)throw Error('Exact quarterly GDP missing');
  const prevQ=x.q===1?4:x.q-1,prevY=x.q===1?Number(x.year)-1:Number(x.year);
  const p=new RegExp('following (growth|fall|decline|increase) of '+n+'% in Quarter '+prevQ+' \\([^)]*\\) '+prevY,'i').exec(summary.slice(q.index+q[0].length));
  add('uk-gdp-qoq','GDP','quarter on quarter',sign(q[1],q[2]),p?sign(p[1],p[2]):undefined);
  const y=new RegExp('GDP is estimated to be '+n+'% (higher|lower) compared with the same quarter a year ago','i').exec(summary);
  if(y)add('uk-gdp-yoy','GDP','year on year',sign(y[2]==='lower'?'fall':'rise',y[1]));
 }
 return rows;
}
// Compare original and revised prior values only for an exact consecutive monthly series.
export function reconcileOnsVintages(rows){
 const previousPeriod=period=>{const m=/^(\d{4})-(0[1-9]|1[0-2])$/.exec(period||'');if(!m)return null;const month=Number(m[2]);return (Number(m[1])-(month===1?1:0))+'-'+String(month===1?12:month-1).padStart(2,'0');};
 return rows.map(row=>{
  if(row.revisedPrevious||!row.previous||!row.actual||row.release_stage!=='initial')return row;
  const period=previousPeriod(row.reference);if(!period)return row;
  const matches=rows.filter(p=>p!==row&&p.provider===row.provider&&p.currency===row.currency&&p.series_key===row.series_key&&p.reference===period&&p.release_stage===row.release_stage&&p.actual?.metric===row.previous.metric&&p.actual?.value&&p.actual.source&&Date.parse(p.utc)<Date.parse(row.utc));
  if(matches.length!==1)return row;
  const original=matches[0].actual;
  if(original.value===row.previous.value)return {...row,previous:{...original,note:'Original prior-period release; unchanged in current bulletin'}};
  return {...row,previous:{...original,note:'Original prior-period release'},revisedPrevious:{...row.previous,note:'Prior-period value as reported in current bulletin'}};
 });
}
export function mergeOnsMacro(events,rows){rows=reconcileOnsVintages(rows);const out=[...events];for(const row of rows){const pub={...row};const matches=out.map((e,i)=>({e,i})).filter(({e})=>e.provider==='ONS'&&e.currency==='GBP'&&e.name===row.name&&Date.parse(e.utc)===Date.parse(row.utc));if(matches.length===1&&!matches[0].e.cancelled)out[matches[0].i]={...matches[0].e,...pub,scheduleUnconfirmed:false};else if(!matches.length)out.push({...pub,cancelled:false,scheduleUnconfirmed:false});}return out;}
export function archiveOnsMacro(rows,now=new Date()){return reconcileOnsVintages(rows).flatMap(r=>[['actual','actual'],['previous','previous'],['revisedPrevious','revised_previous']].filter(([k])=>r[k]).map(([k,value_kind])=>({provider:'ONS',currency:'GBP',series_key:r.series_key,reference_period:r.reference,release_stage:r.release_stage,released_at:r.utc,observed_at:now.toISOString(),value_kind,metric:r[k].metric,value_text:r[k].value,source_url:r[k].source,source_policy:'official_storage_authorized'})));}
