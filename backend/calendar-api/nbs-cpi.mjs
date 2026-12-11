// Official numeric statistics only; see NBS terms of service, section III.
export const NBS_RELEASES='https://www.stats.gov.cn/sj/zxfb/';
const provider='National Bureau of Statistics of China',credit='Quoted from the website of the National Bureau of Statistics: www.stats.gov.cn.';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
function clean(html){if(typeof html!=='string'||html.length>2000000)throw Error('Invalid NBS page');return html.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' ').replace(/<[^>]*>/g,' ').replace(/&nbsp;|&#160;/gi,' ').replace(/\s+/g,' ').trim();}
export function nbsCpiLinks(html){
 if(typeof html!=='string'||html.length>2000000)throw Error('Invalid NBS index');
 const rows=new Map();
 for(const m of html.matchAll(/<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)){
  const label=clean(m[2]),ref=/(\d{4})年(\d{1,2})月份居民消费价格(?:同比|环比)/.exec(label);if(!ref)continue;
  const u=new URL(m[1],NBS_RELEASES);
  if(u.origin!=='https://www.stats.gov.cn'||u.search||u.hash||!/^\/sj\/zxfb\/\d{6}\/t\d{8}_\d+\.html$/.test(u.pathname))continue;
  const month=Number(ref[2]);if(month<1||month>12)continue;
  const key=ref[1]+'-'+String(month).padStart(2,'0');
  if(rows.has(key)&&rows.get(key)!==u.href)throw Error('Ambiguous NBS release');
  rows.set(key,u.href);
 }
 return [...rows].sort((a,b)=>b[0].localeCompare(a[0])).slice(0,2).map(([reference,url])=>({reference,url}));
}
export function parseNbsCpi(html,release,now=new Date()){
 const s=clean(html),u=new URL(release.url);
 if(u.origin!=='https://www.stats.gov.cn'||u.search||u.hash||!/^\/sj\/zxfb\/\d{6}\/t\d{8}_\d+\.html$/.test(u.pathname))throw Error('Wrong NBS source');
 const [y,m]=release.reference.split('-').map(Number),prefix=y+'年'+m+'月份';
 if(!Number.isInteger(y)||m<1||m>12||!s.includes(prefix+'居民消费价格'))throw Error('Wrong reference');
 const stamp=/\/t(\d{4})(\d{2})(\d{2})_/.exec(u.pathname),date=stamp.slice(1).join('-');
 // Require publisher page's visible timestamp, not the filename alone.
 const pub=new RegExp('(?:'+date+'|'+date.replace(/-/g,'/')+')'+'\\s+09:30(?::00)?').exec(s);
 if(!pub||!Number.isFinite(Date.parse(date)))throw Error('Missing original release timestamp');
 const utc=date+'T01:30:00Z',lag=(Number(stamp[1])-y)*12+Number(stamp[2])-m;
 if(lag<0||lag>2||Date.parse(utc)>now.getTime())throw Error('Invalid release date');
 if(/不得转载|未经许可不得转载/.test(s))throw Error('Restricted publication');
 const compact=s.replace(/\s+/g,'');
 const start=compact.indexOf(prefix+'，全国居民消费价格');
 const summary=start<0?'':compact.slice(start,start+1800);
 if(!summary.startsWith(prefix+'，全国居民消费价格'))throw Error('Missing original headline');
 const rows=[];
 const add=(basis,metric,match)=>{if(!match)return;const n=match[1]==='持平'?0:Number(match[2])*(match[1]==='下降'?-1:1);if(!Number.isFinite(n)||Math.abs(n)>100)throw Error('Invalid CPI reading');rows.push({provider,currency:'CNY',name:'CPI — '+months[m-1]+' ('+basis+')',reference:release.reference,date,utc,url:u.href,impact:'High',attribution:credit,actual:{value:n.toFixed(1)+'%',source:u.href,metric},cancelled:false,scheduleUnconfirmed:false});};
 const num='(上涨|下降|持平)(?:([0-9]+(?:\\.[0-9]+)?)%)?';
 add('year on year','China CPI, year on year',new RegExp('^'+prefix+'，全国居民消费价格同比'+num).exec(summary));
 add('month on month','China CPI, month on month',new RegExp(m+'月份，全国居民消费价格环比'+num).exec(summary));
 if(!rows.length)throw Error('No exact NBS reading');
 return rows;
}
export function linkNbsPrevious(rows){
 return rows.map(r=>{const [y,m]=r.reference.split('-').map(Number),prior=(m===1?y-1:y)+'-'+String(m===1?12:m-1).padStart(2,'0');const candidates=rows.filter(x=>x.reference===prior&&x.actual.metric===r.actual.metric&&Date.parse(x.utc)<Date.parse(r.utc));return candidates.length===1?{...r,previous:candidates[0].actual}:r;});
}
