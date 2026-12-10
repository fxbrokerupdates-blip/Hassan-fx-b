// BEA archive is public domain unless otherwise specified:
 // https://www.bea.gov/help/faq/147
const BASE='https://www.bea.gov';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const ordinal=['','first','second','third','fourth'];
function clean(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Document outside bounds');
 return raw.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|thinsp|ensp|emsp);|&#(?:160|8201);/gi,' ').replace(/&amp;/gi,'&').replace(/&#(?:x([0-9a-f]+)|(\d+));/gi,(m,h,d)=>{const n=h?parseInt(h,16):Number(d);return Number.isInteger(n)&&n>0&&n<=0x10ffff?String.fromCodePoint(n):m}).replace(/\s+/g,' ').trim();
}
function officialUrl(path){
 const u=new URL(path,BASE);
 if(u.origin!==BASE||u.search||u.hash||u.username||u.password||!/^\/news\/\d{4}\/gdp-(?:advance|second|third)-estimate[a-z0-9-]*\/?$/.test(u.pathname))throw Error('Unapproved GDP source');
 return u.href.replace(/\/$/,'');
}
export function archiveLinks(raw){
 if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Archive exceeds bound');
 const links=new Set();
 for(const m of raw.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/gi)){try{links.add(officialUrl(m[1]));}catch{}}
 if(links.size>100)throw Error('Unexpected archive listing size');
 return [...links];
}
const head=/^GDP\s*\((Advance|Second|Third) Estimate\)[^<>]{0,220},\s*([1-4])(?:st|nd|rd|th) Quarter(?: and Year)?\s+(\d{4})(?:;\s*State PCE,\s*\d{4})?$/i;
export function parseVintage(raw,url,observedAt=new Date()){
 const source=officialUrl(url);
 const headings=[...raw.matchAll(/<h1\b[^>]*>([\s\S]*?)<\/h1>/gi)].map(m=>head.exec(clean(m[1]))).filter(Boolean);
 if(headings.length!==1)throw Error('Ambiguous GDP headline');
 const [,stage,q,year]=headings[0],text=clean(raw);
 const times=[...text.matchAll(/EMBARGOED UNTIL RELEASE AT\s+8:30\s+a\.m\.\s+(EST|EDT),\s+(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday),\s+([A-Za-z]+)\s+(\d{1,2}),\s+(\d{4})/gi)];
 if(times.length!==1)throw Error('Exact release date/time not published in expected form');
 const [,zone,month,day,y]=times[0];
 const monthIndex=months.findIndex(m=>m.toLowerCase()===month.toLowerCase());
 if(monthIndex<0)throw Error('Invalid month');
 const date=y+'-'+String(monthIndex+1).padStart(2,'0')+'-'+day.padStart(2,'0');
 const hour=zone.toUpperCase()==='EST'?'13':'12';
 const stamp=new Date(date+'T'+hour+':30:00Z');
 if(!Number.isFinite(stamp.getTime())||stamp.toISOString().slice(0,10)!==date||stamp>observedAt)throw Error('Invalid or unreleased observation');
 const tz=new Intl.DateTimeFormat('en-US',{timeZone:'America/New_York',hour:'numeric',minute:'2-digit',hour12:false}).format(stamp);
 if(tz!=='08:30')throw Error('Timezone offset inconsistent');
 const wording=new RegExp('Real gross domestic product \\(GDP\\) (increased|decreased) at an annual rate of (\\d+(?:\\.\\d+)?) percent in the '+ordinal[Number(q)]+' quarter of '+year+'\\b','i');
 const value=wording.exec(text.replace(/\(\s+/g,'(').replace(/\s+\)/g,')'));
 if(!value)throw Error('Exact GDP measure not present');
 const n=Number(value[2])*(value[1].toLowerCase()==='decreased'?-1:1);
 if(!Number.isFinite(n)||Math.abs(n)>200)throw Error('Out of bounds measure');
 return {provider:'BEA',currency:'USD',series_key:'real-gdp-saar',reference_period:year+'-Q'+q,release_stage:stage.toLowerCase(),released_at:stamp.toISOString(),observed_at:observedAt.toISOString(),value_kind:'actual',metric:'Real GDP, seasonally adjusted annual rate',value_text:n.toFixed(1)+'% annualized',source_url:source,source_policy:'official_storage_authorized'};
}
async function read(url){
 const response=await fetch(url,{redirect:'error',signal:AbortSignal.timeout(12000),headers:{Accept:'text/html','User-Agent':'FXBrokerUpdates public release-vintage archive'}});
 if(!response.ok||!response.body)throw Error('Official HTTP '+response.status);
 const chunks=[];let count=0;const reader=response.body.getReader();
 try{while(true){const {done,value}=await reader.read();if(done)break;count+=value.byteLength;if(count>2000000)throw Error('Response too large');chunks.push(value);}}finally{await reader.cancel().catch(()=>{});}
 return Buffer.concat(chunks).toString('utf8');
}
export async function collectVintages(pageCount=3){
 if(!Number.isInteger(pageCount)||pageCount<1||pageCount>5)throw Error('Archive page count exceeds bound');
 const urls=new Set(),observations=[],failures=[];
 for(let page=0;page<pageCount;page++){
  const url=BASE+'/news/archive?field_related_product_target_id=451&page='+page;
  try{for(const link of archiveLinks(await read(url)))urls.add(link)}catch(e){failures.push({url,error:e.message})}
 }
 // Sequential bounded reads; no access restriction circumvention or mass crawling.
 const seen=new Set();
 for(const url of [...urls].slice(0,50)){
  try{const row=parseVintage(await read(url),url);const key=[row.reference_period,row.release_stage,row.released_at].join('|');
   if(seen.has(key))continue;seen.add(key);observations.push(row);
  }catch(e){failures.push({url,error:e.message})}
 }
 return {discovered:urls.size,observations,failures};
}
