export const NZ_PAGE='https://www.stats.govt.nz/release-calendar/';
export const NZ_CREDIT='This work is based on/includes Stats NZ’s data which are licensed by Stats NZ for reuse under the Creative Commons Attribution 4.0 International licence.';
const origin=new URL(NZ_PAGE).origin;
export function findNzFeed(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid publisher page');
 const found=new Set();
 for(const m of raw.matchAll(/<a\b([^>]*)>([\s\S]*?)<\/a>/gi)){
  const href=m[1].match(/\bhref\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s"'=<>]+))/i);
  if(!href)continue;
  const label=(m[2].replace(/<[^>]+>/g,' ')+ ' '+[...m[1].matchAll(/(?:aria-label|title)\s*=\s*["']([^"']+)["']/gi)].map(x=>x[1]).join(' ')).replace(/&(?:nbsp|#160|#xA0);/gi,' ').replace(/\s+/g,' ');
  if(!/download\s+ics\s+calendar\s+file/i.test(label))continue;
  const u=new URL((href[1]||href[2]||href[3]).replace(/&amp;/g,'&'),NZ_PAGE);
  if(u.origin!==origin||u.username||u.password||u.hash)throw Error('Unexpected subscription origin');
  found.add(u.href);
 }
 if(found.size!==1)throw Error('Expected one official ICS download link');return [...found][0];
}
function dateOnly(value){
 const m=/^(\d{4})(\d{2})(\d{2})(?:T\d{6}Z?)?$/.exec(value);
 if(!m)throw Error('Unsupported schedule date');
 const date=m[1]+'-'+m[2]+'-'+m[3];
 if(!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date)throw Error('Invalid date');
 return date;
}
function title(s){
 const m=/^(Gross domestic product|Consumers price index|Labour market statistics|Overseas merchandise trade|Selected price indexes|Electronic card transactions|Balance of payments and international investment position|Building consents issued)\s*:\s*(.+)$/i.exec(s);
 if(!m)return null;
 const names={'gross domestic product':['GDP','High'],'consumers price index':['CPI','High'],'labour market statistics':['Labour market statistics','High'],'overseas merchandise trade':['Trade balance','Medium'],'selected price indexes':['Selected price indexes','Medium'],'electronic card transactions':['Electronic card transactions','Medium'],'balance of payments and international investment position':['Balance of payments','Medium'],'building consents issued':['Building consents','Medium']};
 const [name,impact]=names[m[1].toLowerCase()];return {name:name+' — '+m[2],impact};
}
export function parseNzCalendar(raw){
 if(typeof raw!=='string'||raw.length>2_000_000||!/^BEGIN:VCALENDAR\s/im.test(raw)||!/^END:VCALENDAR\s*$/im.test(raw))throw Error('Invalid calendar');
 const rows=new Map();let event=null;
 for(const line of raw.replace(/\r?\n[ \t]/g,'').split(/\r?\n/)){
  if(line==='BEGIN:VEVENT'){if(event)throw Error('Nested event');event=new Map();continue;}
  if(line==='END:VEVENT'){
   if(!event)throw Error('Malformed calendar');
   const summary=event.get('SUMMARY')?.value.replace(/\\([,;\\])/g,'$1').trim()||'',info=title(summary);
   if(info){
    const uid=event.get('UID')?.value,dt=event.get('DTSTART'),status=event.get('STATUS')?.value||'CONFIRMED';
    if(!uid||uid.length>300||!dt||event.has('RRULE')||event.has('RECURRENCE-ID')||!['CONFIRMED','CANCELLED','TENTATIVE'].includes(status))throw Error('Unsupported identity');
    let date=dateOnly(dt.value);
    if(dt.value.endsWith('Z')&&dt.value.includes('T')){
     const m=/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(dt.value),d=new Date(m[1]+'-'+m[2]+'-'+m[3]+'T'+m[4]+':'+m[5]+':'+m[6]+'Z');
     if(!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==date||d.toISOString().slice(11,19)!==m[4]+':'+m[5]+':'+m[6])throw Error('Invalid UTC date');
     const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Pacific/Auckland',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);
     date=['year','month','day'].map(k=>parts.find(p=>p.type===k).value).join('-');
    }else if(dt.value.includes('T')&&!/TZID=(?:Pacific\/Auckland|New Zealand Standard Time)(?:;|$)/i.test(dt.params))throw Error('Unknown local timezone');
    const key='nz:'+uid;if(rows.has(key))throw Error('Duplicate release identity');
    rows.set(key,{...info,uid:key,date,utc:null,currency:'NZD',provider:'Stats NZ',url:NZ_PAGE,attribution:NZ_CREDIT,cancelled:status==='CANCELLED'});
   }event=null;continue;
  }
  if(event){const m=/^([A-Z-]+)((?:;[^:]*)?):(.*)$/i.exec(line);if(m&&['SUMMARY','UID','DTSTART','STATUS','RRULE','RECURRENCE-ID'].includes(m[1].toUpperCase())){const k=m[1].toUpperCase();if(event.has(k))throw Error('Duplicate property');event.set(k,{params:m[2],value:m[3]});}}
 }
 if(event||!rows.size||rows.size>500)throw Error('No supported releases');return [...rows.values()];
}
export function mergeNzSchedule(events,rows){
 const key=e=>e.provider+'|'+e.name+'|'+e.date;
 const map=new Map(events.map(e=>[key(e),e]));
 for(const row of rows){const k=key(row);const prior=map.get(k);map.set(k,{...row,...prior,uid:row.uid,attribution:row.attribution,cancelled:row.cancelled});}
 return [...map.values()];
}
