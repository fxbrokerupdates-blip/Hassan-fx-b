export const ECB_CALENDAR='https://www.ecb.europa.eu/press/calendars/mgcgc/html/index.en.html';
export const EUROSTAT_CALENDAR='https://ec.europa.eu/eurostat/news/euro-indicators/release-calendar';
export const EUROSTAT_TERMS='https://ec.europa.eu/eurostat/help/copyright-notice';
// Only dates published by the ECB. No invented decision times or outcomes.
export function parseEcbSchedule(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid calendar');
 const plain=raw.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,' ').replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160|#8239);/gi,' ').replace(/&#(?:x([a-f0-9]+)|(\d+));/gi,(m,h,d)=>{const n=h?parseInt(h,16):Number(d);return n>0&&n<=0x10ffff?String.fromCodePoint(n):m;}).replace(/\s+/g,' ');
 const re=/\b(\d{2})\/(\d{2})\/(\d{4})\s+Governing Council of the ECB:\s+monetary policy meeting\b(?:(?!\d{2}\/\d{2}\/\d{4})[\s\S]){0,250}?\(Day 2\),?\s+followed by press conference/gi;
 const seen=new Set(),rows=[];
 for(const m of plain.matchAll(re)){
  const date=m[3]+'-'+m[2]+'-'+m[1],t=Date.parse(date);if(!Number.isFinite(t)||new Date(t).toISOString().slice(0,10)!==date)throw Error('Invalid ECB date');
  if(seen.has(date))continue;seen.add(date);
  rows.push({uid:'ecb:policy:'+date,date,utc:null,currency:'EUR',provider:'ECB',name:'ECB monetary policy meeting — final day',impact:'High',url:ECB_CALENDAR,cancelled:false});
 }
 if(!rows.length||rows.length>100)throw Error('No supported ECB meeting dates');
 return rows.sort((a,b)=>a.date.localeCompare(b.date));
}
export function mergeEcbSchedule(events,rows){
 const byDate=new Map(rows.map(x=>[x.date,x]));
 const out=events.map(e=>{
  if(e.provider!=='ECB'||e.name!=='ECB monetary policy meeting — final day'||!byDate.has(e.date))return e;
  const official=byDate.get(e.date);byDate.delete(e.date);
  return {...official,...e,uid:official.uid};
 });
 return [...out,...byDate.values()];
}
