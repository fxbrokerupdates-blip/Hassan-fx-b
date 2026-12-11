// Official ABS releases are CC BY 4.0 unless explicitly excepted.
// https://www.abs.gov.au/website-privacy-copyright-and-disclaimer
export const ABS_CPI='https://www.abs.gov.au/statistics/economy/price-indexes-and-inflation/consumer-price-index-australia/';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const provider='Australian Bureau of Statistics',credit='Source: Australian Bureau of Statistics (adapted; CC BY 4.0)';
function clean(raw){if(typeof raw!=='string'||raw.length>2000000)throw Error('Invalid ABS document');return raw.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&nbsp;|&#160;/gi,' ').replace(/\s+/g,' ').trim();}
export function parseAbsCpi(raw,now=new Date()){
 const s=clean(raw),head=new RegExp('Consumer Price Index, Australia,? ('+months.join('|')+') (\\d{4})','i').exec(s);
 if(!head)throw Error('Missing ABS reference period');
 const month=months.find(m=>m.toLowerCase()===head[1].toLowerCase()),year=Number(head[2]),i=months.indexOf(month),priorMonth=months[(i+11)%12],priorYear=i===0?year-1:year,reference=year+'-'+String(i+1).padStart(2,'0');
 const url=ABS_CPI+month.slice(0,3).toLowerCase()+'-'+year,release=/\bReleased\s+(\d{1,2})\/(\d{1,2})\/(\d{4})\b/i.exec(s);
 if(!release)throw Error('Missing publication date');
 const date=release[3]+'-'+release[2].padStart(2,'0')+'-'+release[1].padStart(2,'0');
 const dates=[...new Set([...raw.matchAll(/datetime\s*=\s*["'](\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)["']/gi)].map(x=>x[1]).filter(x=>x.startsWith(date)))];
 if(dates.length!==1||Date.parse(dates[0])>now.getTime())throw Error('Unverified release timestamp');
 const utc=dates[0],parts=new Intl.DateTimeFormat('en-GB',{timeZone:'Australia/Sydney',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(new Date(utc));
 const lag=(Number(date.slice(0,4))-year)*12+Number(date.slice(5,7))-(i+1);
 if(parts!=='11:30'||lag<0||lag>3)throw Error('Incorrect ABS release time or reference');
 const num='([+-]?\\d+(?:\\.\\d+)?)',rows=[];
 const value=(n,metric)=>({value:Number(n).toFixed(1)+'%',source:url,metric});
 function add(label,basis,metric,match,previous){if(!match||!Number.isFinite(Number(match))||Math.abs(Number(match))>100)return;rows.push({provider,currency:'AUD',name:label+' — '+month+' ('+basis+')',date,utc,url,reference,impact:'High',attribution:credit,actual:value(match,metric),...(previous!==undefined?{previous:{...value(previous,metric),note:'Prior period as reported in this publication'}}:{}),cancelled:false,scheduleUnconfirmed:false});}
 for(const [prefix,label,metric] of [['CPI annual inflation','CPI','Australian CPI, annual change'],['Trimmed mean annual inflation','Trimmed mean CPI','Australian trimmed mean CPI, annual change']]){
  const pattern=new RegExp(prefix+' was '+num+' per cent in the 12 months to '+month+' '+year+', (?:up|down|unchanged) from '+num+' per cent in the 12 months to '+priorMonth+' '+priorYear,'i'),m=pattern.exec(s);
  if(m)add(label,'year on year',metric,m[1],m[2]);
 }
 const m=new RegExp('In the month of '+month+', the CPI (rose|fell) '+num+'% in original and '+num+'% in seasonally adjusted terms','i').exec(s);
 if(m){const sign=m[1].toLowerCase()==='fell'?-1:1;add('CPI','month on month, original','Australian CPI, original monthly change',sign*Number(m[2]));add('CPI','month on month, seasonally adjusted','Australian CPI, seasonally adjusted monthly change',sign*Number(m[3]));}
 if(!rows.length)throw Error('No exact ABS CPI readings');
 return rows;
}
export function mergeRegionalCpi(events,rows){
 const out=[...events];
 for(const r of rows){const matches=out.filter(e=>e.provider===r.provider&&e.currency===r.currency&&e.name===r.name&&e.date===r.date&&Date.parse(e.utc)===Date.parse(r.utc));
 if(matches.some(e=>e.cancelled))continue;
 for(let i=out.length-1;i>=0;i--)if(matches.includes(out[i]))out.splice(i,1);
 out.push({...matches[0],...r,previous:r.previous??matches[0]?.previous});}
 return out;
}
