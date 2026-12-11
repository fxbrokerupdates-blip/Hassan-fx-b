export const BEA_CURRENT='https://www.bea.gov/news/current-releases';
export const BOC_POLICY='https://www.bankofcanada.ca/core-functions/monetary-policy/key-interest-rate/';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
function clean(raw){if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid document');return raw.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,' ').replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi,' ').replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|#160);/gi,' ').replace(/&(?:ndash|mdash|#8211|#8212);/gi,'-').replace(/[–—−]/g,'-').replace(/&#(?:x([0-9a-f]+)|(\d+));/gi,(m,h,d)=>{const cp=h?parseInt(h,16):Number(d);return Number.isInteger(cp)&&cp>0&&cp<=0x10ffff?String.fromCodePoint(cp):m;}).replace(/&(?:thinsp|ensp|emsp|nbsp);/gi,' ').replace(/&amp;/gi,'&').replace(/\s+/g,' ').trim();}
function day(raw){const m=new RegExp('^('+months.join('|')+')\\s+(\\d{1,2}),\\s+(\\d{4})$').exec(raw);if(!m)throw Error('Invalid publication date');const d=m[3]+'-'+String(months.indexOf(m[1])+1).padStart(2,'0')+'-'+m[2].padStart(2,'0');if(!Number.isFinite(Date.parse(d))||new Date(d).toISOString().slice(0,10)!==d)throw Error('Invalid date');return d;}
const headline=/^GDP\s*\((Advance|Second|Third) Estimate\)[^<>]{0,200},\s*([1-4])(?:st|nd|rd|th) Quarter(?: and Year)?\s+(\d{4})$/i;
export function findGdpRelease(raw){if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid list');const urls=new Set();for(const a of raw.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)){if(!headline.test(clean(a[2])))continue;const u=new URL(a[1],BEA_CURRENT);if(u.origin!=='https://www.bea.gov'||!/^\/news\/\d{4}\/[a-z0-9-]+\/?$/.test(u.pathname)||u.search||u.hash||u.username||u.password)continue;urls.add(u.href);}if(urls.size!==1)throw Error('Ambiguous or absent GDP release');return [...urls][0];}
export function parseGdpRelease(raw,url){const u=new URL(url);if(u.origin!=='https://www.bea.gov'||!/^\/news\/\d{4}\/[a-z0-9-]+\/?$/.test(u.pathname))throw Error('Invalid source');const h=[...raw.matchAll(/<h1\b[^>]*>([\s\S]*?)<\/h1>/gi)].map(m=>clean(m[1])).map(s=>headline.exec(s)).filter(Boolean);if(h.length!==1)throw Error('Missing exact GDP headline');const [,stage,q,y]=h[0],text=clean(raw);const dates=[...text.matchAll(/EMBARGOED UNTIL RELEASE AT\s+\d{1,2}:\d{2}\s+[ap]\.m\.\s+(?:EST|EDT|ET),\s+(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday),\s+([A-Za-z]+\s+\d{1,2},\s+\d{4})/gi)];if(dates.length!==1)throw Error('Missing publication date');const date=day(dates[0][1]);const ordinal=['','first','second','third','fourth'][Number(q)];const re=new RegExp('Real gross domestic product \\(GDP\\) (increased|decreased) at an annual rate of (\\d+(?:\\.\\d+)?) percent in the '+ordinal+' quarter of '+y+'\\b','i');const m=re.exec(text.replace(/\(\s+/g,'(').replace(/\s+\)/g,')').replace(/\s+([.,])/g,'$1'));if(!m)throw Error('Unsupported GDP wording');const value=(Number(m[2])*(m[1].toLowerCase()==='decreased'?-1:1)).toFixed(1)+'% annualized';return {date,reference:y+'-Q'+q,stage:stage.toLowerCase(),actual:{value,source:u.href,metric:'Real GDP, seasonally adjusted annual rate'}};}
export function parseBocPolicy(raw){if(typeof raw!=='string'||raw.length>2_000_000)throw Error('Invalid document');const tables=[...raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)].filter(m=>/Date\*?\s+Target \(%\)\s+Change \(%\)/i.test(clean(m[0])));if(tables.length!==1)throw Error('Missing policy rate table');const rows=[];const seen=new Set();for(const tr of tables[0][0].matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)){const cells=[...tr[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(m=>clean(m[2]));if(!cells.length||/^Date\*?$/i.test(cells[0]))continue;if(cells.length!==3||! /^-?\d+(?:\.\d{1,4})?$/.test(cells[1]))throw Error('Invalid policy row');const date=day(cells[0]);if(seen.has(date)||Math.abs(Number(cells[1]))>100)throw Error('Invalid policy value');seen.add(date);rows.push({date,actual:{value:Number(cells[1]).toFixed(2)+'%',source:BOC_POLICY,metric:'Announced target for overnight rate'}});}if(!rows.length||rows.length>100)throw Error('No policy observations');rows.sort((a,b)=>b.date.localeCompare(a.date));return rows.map((e,i)=>({...e,previous:rows[i+1]?.actual}));}
export function enrichOfficialMacro(events,gdp,policy,now){return events.map(e=>{if(e.cancelled||!e.utc||!Number.isFinite(Date.parse(e.utc))||Date.parse(e.utc)>now.getTime())return e;const m=/^GDP — Q([1-4]) (advance|second|third) estimate$/.exec(e.name);if(e.provider==='BEA'&&e.currency==='USD'&&m){const r=gdp.find(x=>x.date===e.date&&x.stage===m[2]&&x.reference.endsWith('-Q'+m[1])&&(!e.reference||x.reference===e.reference));if(r)return {...e,actual:r.actual};}if(e.provider==='Bank of Canada'&&e.currency==='CAD'&&e.name==='Bank of Canada interest rate announcement'){const r=policy.find(x=>x.date===e.date);if(r)return {...e,actual:r.actual,previous:r.previous??e.previous};}return e;});}

/** Original CPI publication: never substitute a seasonally revised series for release vintage. */
export function blsCpiArchive(date){
 if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date)throw Error('Invalid date');
 return 'https://www.bls.gov/news.release/archives/cpi_'+date.slice(5,7)+date.slice(8,10)+date.slice(0,4)+'.htm';
}
export function parseBlsCpi(raw,release,now=new Date()){
 if(release.name==='CPI'){
  const heading=new RegExp('CONSUMER PRICE INDEX\\s*-\\s*('+months.join('|')+') (\\d{4})\\b','i').exec(clean(raw));
  if(!heading)throw Error('Missing official CPI reference');
  const month=months.find(x=>x.toLowerCase()===heading[1].toLowerCase()),y=Number(heading[2]),lag=(Number(release.date.slice(0,4))-y)*12+Number(release.date.slice(5,7))-(months.indexOf(month)+1);
  if(lag<0||lag>3)throw Error('Implausible CPI reference');
  release={...release,name:'CPI — '+month,reference:y+'-'+String(months.indexOf(month)+1).padStart(2,'0')};
 }
 const ref=/^CPI — ([A-Za-z]+)$/.exec(release.name),month=ref&&months.indexOf(ref[1]);
 if(!ref||month<0||release.provider!=='BLS'||release.currency!=='USD'||release.cancelled||!release.utc||!Number.isFinite(Date.parse(release.utc))||Date.parse(release.utc)>now.getTime())throw Error('Wrong CPI identity');
 const year=Number(release.date.slice(0,4))-(month+1>Number(release.date.slice(5,7))?1:0);if(release.reference&&release.reference!==year+'-'+String(month+1).padStart(2,'0'))throw Error('CPI reference mismatch');
 const prior=months[(month+11)%12],source=blsCpiArchive(release.date),txt=clean(raw);
 const stamp=new RegExp('(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday), '+months[Number(release.date.slice(5,7))-1]+' '+Number(release.date.slice(8,10))+', '+release.date.slice(0,4)+'\\s+USDL-','i');
 const h=new RegExp('CONSUMER PRICE INDEX\\s*-\\s*'+ref[1]+' '+year,'i');
 if(!stamp.test(txt)||!h.test(txt))throw Error('Wrong publication date or month');
 const summary=txt.slice(txt.search(h)+h.exec(txt)[0].length,txt.search(h)+h.exec(txt)[0].length+1800);
 const m=new RegExp('The Consumer Price Index for All Urban Consumers \\(CPI-U\\) (increased|decreased|rose|fell) (\\d+(?:\\.\\d+)?) percent on a seasonally adjusted basis in '+ref[1]+'(?: after (rising|falling|increasing|decreasing) (\\d+(?:\\.\\d+)?) percent in '+prior+'\\b)?','i').exec(summary);
 if(!m)throw Error('Exact monthly CPI missing');
 const number=(w,v)=>{const n=Number(v);if(!Number.isFinite(n)||n>100)throw Error('CPI invalid');return (/(decreas|fell|fall)/i.test(w)?-n:n).toFixed(1)+'%';};
 const metric='CPI-U all items, seasonally adjusted monthly change',value=v=>({value:v,source,metric});
 return {...release,name:release.name+' (month on month)',reference:year+'-'+String(month+1).padStart(2,'0'),url:source,actual:value(number(m[1],m[2])),...(m[3]?{previous:value(number(m[3],m[4]))}:{}),scheduleUnconfirmed:false};
}
export function parseBlsCpiAll(raw,release,now=new Date()){
 const base=parseBlsCpi(raw,release,now),txt=clean(raw),month=months[Number(base.reference.slice(5))-1],year=base.reference.slice(0,4);
 const h=new RegExp('CONSUMER PRICE INDEX\\s*-\\s*'+month+' '+year,'i'),start=txt.search(h);
 const summary=txt.slice(start,start+2400).split(/Table A\./i)[0];
 const dir=(w,v)=>(/decreas|fell|fall|declin/i.test(w)?-Number(v):Number(v)).toFixed(1)+'%';
 const rows=[base],num='(increased|decreased|rose|fell|declined) (\\d+(?:\\.\\d+)?) percent';
 const add=(label,basis,metric,pattern)=>{const m=pattern.exec(summary);if(!m||Number(m[2])>100)return;const value={value:dir(m[1],m[2]),source:base.url,metric};rows.push({...base,name:label+' — '+month+' ('+basis+')',actual:value,previous:undefined});};
 add('CPI','year on year','CPI-U all items, unadjusted annual change',new RegExp('Over the last 12 months, the all items index '+num+' before seasonal adjustment','i'));
 add('Core CPI','month on month','CPI-U less food and energy, seasonally adjusted monthly change',new RegExp('The index for all items less food and energy '+num+' in '+month+'\\b','i'));
 add('Core CPI','year on year','CPI-U less food and energy, unadjusted annual change',new RegExp('The all items less food and energy index '+num+' over the year','i'));
 return rows;
}
export function mergeBlsCpi(events,rows){
 const out=[...events];
 for(const r of rows){const names=[r.name];if(/^CPI — [A-Za-z]+ \(month on month\)$/.test(r.name))names.push('CPI',r.name.replace(' (month on month)',''));
  const matches=out.filter(e=>e.provider==='BLS'&&e.currency==='USD'&&e.date===r.date&&Date.parse(e.utc)===Date.parse(r.utc)&&names.includes(e.name));
  if(matches.some(e=>e.cancelled))continue;
  const prior=matches.find(e=>e.name===r.name);
  for(let i=out.length-1;i>=0;i--)if(matches.includes(out[i]))out.splice(i,1);
  out.push({...r,previous:r.previous??prior?.previous});
 }
 return out;
}
export function bocPressUrl(date){
 if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date)throw Error('Invalid date');
 return 'https://www.bankofcanada.ca/'+date.slice(0,4)+'/'+date.slice(5,7)+'/fad-press-release-'+date+'/';
}
export function parseBocPress(raw,date){
 const source=bocPressUrl(date),text=clean(raw);
 const label=months[Number(date.slice(5,7))-1]+' '+Number(date.slice(8,10))+', '+date.slice(0,4);
 if(!text.includes(label))throw Error('Wrong decision date');
 const m=/The Bank of Canada today (increased|raised|reduced|lowered|decreased) its target for the overnight rate by (\d{1,3}) basis points to (\d+(?:\.\d+)?)%/i.exec(text);
 const u=/The Bank of Canada today (?:held|maintained) its target for the overnight rate at (\d+(?:\.\d+)?)%/i.exec(text);
 if(!m&&!u)throw Error('Exact policy decision absent');
 const n=Number(m?m[3]:u[1]),p=m?n+(/increased|raised/i.test(m[1])?-1:1)*Number(m[2])/100:n;
 if(!Number.isFinite(n)||!Number.isFinite(p)||Math.abs(n)>100||Math.abs(p)>100)throw Error('Invalid policy rate');
 const v=value=>({value:value.toFixed(2)+'%',source,metric:'Announced target for overnight rate'});
 return {date,actual:v(n),previous:v(p)};
}
