export const JP_LABOUR='https://www.stat.go.jp/english/data/roudou/1543.htm';
export const JP_TERMS='https://www.stat.go.jp/english/info/riyou.html';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
function plain(s){return s.replace(/<br\s*\/?>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160|#xA0);/gi,' ').replace(/\s+/g,' ').trim();}
export function parseJapanLabour(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid source');
 const result=new Map();
 for(const t of raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)){
  const text=plain(t[0]);if(!text.includes('Basic tabulation')||!text.includes('Date of release')||!text.includes('Reference month'))continue;
  let year=null,last=null;
  for(const tr of t[0].matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)){
   const cells=[...tr[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(m=>plain(m[2]));
   if(cells.length<2)continue;
   const ref=/^(?:(20\d{2})\s+)?(January|February|March|April|May|June|July|August|September|October|November|December)\b/.exec(cells[0]);
   const date=/^(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2})(?:,\s*(20\d{2}))?$/.exec(cells[1]);
   if(!ref||!date)continue;
   if(date[3])year=Number(date[3]);else if(!year)throw Error('Missing explicit release year');
   const d=year+'-'+String(months.indexOf(date[1])+1).padStart(2,'0')+'-'+date[2].padStart(2,'0');
   if(!Number.isFinite(Date.parse(d))||new Date(d).toISOString().slice(0,10)!==d||last&&d<=last)throw Error('Ambiguous release chronology');
   last=d;result.set(d,{uid:'jp:labour:'+d,date:d,utc:null,currency:'JPY',provider:'Statistics Bureau of Japan',name:'Japan Labour Force Survey — '+ref[2],impact:'High',url:JP_LABOUR,attribution:'Source: Statistics Bureau of Japan (release schedule, adapted)',cancelled:false});
  }
 }
 if(result.size<3||result.size>30)throw Error('Unsupported Japan release table');
 return [...result.values()];
}
export function mergeJapanSchedule(events,rows){
 const key=e=>e.provider+'|'+e.name+'|'+e.date;
 const map=new Map(events.map(e=>[key(e),e]));
 for(const row of rows){const k=key(row);map.set(k,{...row,...map.get(k),uid:row.uid,attribution:row.attribution});}
 return [...map.values()];
}
