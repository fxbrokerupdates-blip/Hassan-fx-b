// First-party BLS release summaries. No historical-series estimates or inferred vintages.
export const BLS_RELEASES=Object.freeze({
 cpi:'https://www.bls.gov/news.release/cpi.nr0.htm',
 ppi:'https://www.bls.gov/news.release/ppi.nr0.htm',
 empsit:'https://www.bls.gov/news.release/empsit.nr0.htm'
});
const MONTHS=['January','February','March','April','May','June','July','August','September','October','November','December'];
const HEAD={cpi:'CONSUMER PRICE INDEX',ppi:'PRODUCER PRICE INDEXES',empsit:'THE EMPLOYMENT SITUATION'};
const change='(rose|increased|advanced|fell|decreased|declined|edged up|edged down|dropped)';
const signed=(verb,num)=>Number(num)*(/fell|decreased|declined|down|dropped/i.test(verb)?-1:1);
function clean(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid release');
 return raw.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,' ').replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&(?:mdash|ndash|#8211|#8212);/gi,'-').replace(/&minus;|&#8722;/gi,'-').replace(/[–—−]/g,'-').replace(/\s+/g,' ').trim();
}
export function parseBlsRelease(kind,raw){
 if(!Object.hasOwn(HEAD,kind))throw Error('Unknown release');
 const text=clean(raw),head=new RegExp(HEAD[kind]+'\\s*-\\s*('+MONTHS.join('|')+')\\s+(\\d{4})','i').exec(text);
 if(!head)throw Error('Missing release reference');
 const prefix=text.slice(Math.max(0,head.index-1500),head.index),dateMatches=[...prefix.matchAll(/\(ET\)\s+(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday),\s+([A-Za-z]+)\s+(\d{1,2}),\s+(\d{4})/g)];
 const dateMatch=dateMatches.at(-1);
 const index=dateMatch?MONTHS.indexOf(dateMatch[1]):-1;
 if(index<0)throw Error('Missing release publication date');
 const date=dateMatch[3]+'-'+String(index+1).padStart(2,'0')+'-'+dateMatch[2].padStart(2,'0');
 if(!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date)throw Error('Invalid publication date');
 const month=MONTHS.find(m=>m.toLowerCase()===head[1].toLowerCase());
 const reference=head[2]+'-'+String(MONTHS.indexOf(month)+1).padStart(2,'0');
 const intro=text.slice(head.index+head[0].length,head.index+head[0].length+900);
 let actual,unemployment;
 if(kind==='cpi'){
  const m=new RegExp('^The Consumer Price Index for All Urban Consumers \\(CPI-U\\) '+change+' (\\d+(?:\\.\\d+)?) percent on a seasonally adjusted basis in '+month+'\\b','i').exec(intro.trim());
  if(m)actual=signed(m[1],m[2]).toFixed(1)+'%';
 }else if(kind==='ppi'){
  const m=new RegExp('^The Producer Price Index for final demand '+change+' (\\d+(?:\\.\\d+)?) percent in '+month+', seasonally adjusted','i').exec(intro.trim());
  if(m)actual=signed(m[1],m[2]).toFixed(1)+'%';
 }else{
  const m=new RegExp('^Total nonfarm payroll employment (?:'+change+' by ([\\d,]+) in '+month+'|(?:was|changed) (?:essentially unchanged|little) in '+month+' \\(([+-]?[\\d,]+)\\))','i').exec(intro.trim());
  if(m){const value=m[3]?Number(m[3].replaceAll(',','')):signed(m[1],m[2].replaceAll(',',''));if(Number.isSafeInteger(value))actual=String(value);}
  const u=/\bthe unemployment rate (?:changed little at|was unchanged at|was|rose to|fell to|increased to|decreased to|edged up to|edged down to|remained at)\s+(\d+(?:\.\d+)?) percent/i.exec(intro);
  if(u&&Number(u[1])<=100)unemployment=Number(u[1]).toFixed(1)+'%';
 }
 if(actual===undefined&&unemployment===undefined)throw Error('Unsupported release wording');
 return {kind,date,reference,actual,unemployment,source:BLS_RELEASES[kind]};
}
export function attachBlsActuals(events,releases,now){
 const out=[];
 for(const e of events){
  const kind=e.provider==='BLS'&&e.name.startsWith('CPI — ')?'cpi':e.provider==='BLS'&&e.name.startsWith('PPI — ')?'ppi':e.provider==='BLS'&&e.name.startsWith('Employment situation — ')?'empsit':null;
  const release=kind&&releases.find(x=>x.kind===kind&&x.reference===e.reference&&x.date===e.date);
  if(!release||e.cancelled||!e.utc||!Number.isFinite(Date.parse(e.utc))||Date.parse(e.utc)>now.getTime()){out.push(e);continue;}
  const value=(v,metric)=>({value:v,source:release.source,metric,retrievedAt:release.retrievedAt});
  const metric=kind==='empsit'?'Monthly payroll change, seasonally adjusted':'Month-on-month, seasonally adjusted';
  out.push({...e,actual:release.actual!==undefined?value(release.actual,metric):e.actual});
  if(kind==='empsit'&&release.unemployment!==undefined&&!events.some(x=>x.currency==='USD'&&x.utc===e.utc&&x.name==='Unemployment Rate'))out.push({...e,uid:e.uid+':unemployment',name:'Unemployment Rate',actual:value(release.unemployment,'Unemployment rate, seasonally adjusted'),previous:undefined,forecast:undefined,revisedPrevious:undefined});
 }
 return out;
}
