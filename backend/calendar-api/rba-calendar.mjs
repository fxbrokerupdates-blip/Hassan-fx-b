export const RBA_SCHEDULE='https://www.rba.gov.au/schedules-events/board-meeting-schedules.html';
export const RBA_TERMS='https://www.rba.gov.au/copyright/';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
function plain(s){return s.replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&(?:ndash|mdash|#8211|#8212);/gi,'–').replace(/&#x201[34];/gi,'–').replace(/\s+/g,' ').trim();}
export function parseRbaSchedule(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid schedule');
 const out=new Map();
 for(const table of raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)){
  const t=table[0],caption=t.match(/<caption\b[^>]*>([\s\S]*?)<\/caption>/i);if(!caption)continue;
  const year=plain(caption[1]).match(/^Board meeting schedules? (20\d{2})$/i)?.[1];if(!year)continue;
  if(!/Monetary Policy Board/i.test(plain(t))||!/Payments System Board/i.test(plain(t)))continue;
  for(const tr of t.matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)){
   const c=[...tr[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(m=>plain(m[2]));
   if(c.length<2||!months.includes(c[0])||!c[1]||/^[-–—]+$/.test(c[1]))continue;
   const m=/^(\d{1,2})(?:\s+([A-Za-z]+))?\s*[-–—]\s*(\d{1,2})\s+([A-Za-z]+)$/.exec(c[1]);if(!m||m[4]!==c[0]||!months.includes(m[2]||m[4]))throw Error('Unsupported monetary meeting row: '+JSON.stringify(c.slice(0,2)).slice(0,160));
   const date=year+'-'+String(months.indexOf(c[0])+1).padStart(2,'0')+'-'+m[3].padStart(2,'0');const start=year+'-'+String(months.indexOf(m[2]||m[4])+1).padStart(2,'0')+'-'+m[1].padStart(2,'0');if(![start,date].every(d=>Number.isFinite(Date.parse(d))&&new Date(d).toISOString().slice(0,10)===d)||Date.parse(date)-Date.parse(start)!==86400000)throw Error('Invalid meeting date range');
   out.set(date,{uid:'rba:policy:'+date,date,utc:null,currency:'AUD',provider:'Reserve Bank of Australia',name:'RBA monetary policy decision',impact:'High',url:RBA_SCHEDULE,attribution:'Source: Reserve Bank of Australia '+year,cancelled:false});
  }
 }
 if(!out.size||out.size>40)throw Error('No supported RBA meetings');return [...out.values()].sort((a,b)=>a.date.localeCompare(b.date));
}
export function mergeRbaSchedule(events,rows){
 const byDate=new Map(rows.map(x=>[x.date,x]));
 const out=events.map(e=>{if(e.provider!=='Reserve Bank of Australia'||e.name!=='RBA monetary policy decision'||!byDate.has(e.date))return e;const row=byDate.get(e.date);byDate.delete(e.date);return {...row,...e,uid:row.uid,attribution:row.attribution};});
 return [...out,...byDate.values()];
}
