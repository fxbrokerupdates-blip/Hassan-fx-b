// Original publisher release observations; no market consensus is manufactured.
const base='https://www.bea.gov';
export const PCE_INDEX=base+'/news/current-releases';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const measures={
 'Current-dollar personal income':['personal-income-mom','Personal income','Medium'],
 'Current-dollar DPI':['disposable-income-mom','Disposable personal income','Low'],
 'Real DPI':['real-disposable-income-mom','Real disposable personal income','Low'],
 'Current-dollar PCE':['personal-spending-mom','Personal spending','High'],
 'Real PCE':['real-spending-mom','Real personal spending','Medium'],
 'PCE price index':['pce-price-mom','PCE price index','High'],
 'PCE price index excluding food and energy':['core-pce-price-mom','Core PCE price index','High']
};
function clean(x){return x.replace(/<[^>]+>/g,' ').replace(/&(?:nbsp|thinsp|#160);/gi,' ').replace(/&amp;/g,'&').replace(/[−–]/g,'-').replace(/\s+/g,' ').trim();}
function urlOk(s){const u=new URL(s,base);if(u.origin!==base||u.username||u.password||u.hash||u.search||!/^\/news\/\d{4}\/personal-income-and-outlays-[a-z]+-\d{4}\/?$/i.test(u.pathname))throw Error('Unapproved PCE source');return u.href;}
export function findPceLinks(raw){if(typeof raw!=='string'||raw.length>2000000)throw Error('Invalid index');const out=new Set();for(const m of raw.matchAll(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/gi)){try{out.add(urlOk(m[1]));}catch{}}return [...out];}
function number(s){if(!/^-?\d{1,3}(?:\.\d{1,3})?$/.test(s)||Math.abs(Number(s))>100)throw Error('Invalid percent');return Number(s).toFixed(1)+'%';}
export function parsePce(raw,url,now=new Date()){
 const source=urlOk(url);if(typeof raw!=='string'||raw.length>2000000)throw Error('Invalid release');
 const text=clean(raw.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,' '));
 const heads=[...raw.matchAll(/<h1\b[^>]*>([\s\S]*?)<\/h1>/gi)].map(m=>/^Personal Income and Outlays,\s+([A-Za-z]+) (\d{4})$/.exec(clean(m[1]))).filter(Boolean);
 if(heads.length!==1)throw Error('Ambiguous PCE reference period');
 const [,month,year]=heads[0],ix=months.indexOf(month);if(ix<0||!new URL(source).pathname.toLowerCase().includes('/personal-income-and-outlays-'+month.toLowerCase()+'-'+year))throw Error('Reference mismatch');
 const times=[...text.matchAll(/EMBARGOED UNTIL RELEASE AT\s+8:30\s+a\.m\.\s+(EST|EDT),\s+(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday),\s+([A-Za-z]+)\s+(\d{1,2}),\s+(\d{4})/gi)];
 if(times.length!==1)throw Error('Publication time missing');const [,zone,m,d,y]=times[0],mi=months.indexOf(m);if(mi<0)throw Error('Invalid publication month');
 const date=y+'-'+String(mi+1).padStart(2,'0')+'-'+d.padStart(2,'0'),utc=new Date(date+'T'+(zone.toUpperCase()==='EST'?'13':'12')+':30:00Z');if(!Number.isFinite(utc.getTime())||utc>now||utc.toISOString().slice(0,10)!==date||new Intl.DateTimeFormat('en-GB',{timeZone:'America/New_York',hour:'2-digit',minute:'2-digit',hour12:false}).format(utc)!=='08:30')throw Error('Invalid release time');
 const reference=year+'-'+String(ix+1).padStart(2,'0'),previousReference=ix===0?(Number(year)-1)+'-12':year+'-'+String(ix).padStart(2,'0');
 const tables=[...raw.matchAll(/<table\b[^>]*>[\s\S]*?<\/table>/gi)].filter(m=>/Personal Income and Related Measures\s*\[Percent change from preceding month\]/i.test(clean(m[0])));
 if(tables.length!==1)throw Error('Exact measure table absent');
 const rows=[...tables[0][0].matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)].map(m=>[...m[1].matchAll(/<(td|th)\b[^>]*>([\s\S]*?)<\/\1>/gi)].map(c=>clean(c[2])));
 const header=rows.findIndex(a=>a.length===3&&a[0]===''&&a[1]===months[(ix+11)%12]&&a[2]===month);if(header<0)throw Error('Wrong measure columns');
 const out=[],seen=new Set();
 const add=(key,label,impact,basis,actual,previous)=>{const metric=label+', '+basis;out.push({series_key:key,reference,previousReference,date,utc:utc.toISOString(),currency:'USD',name:label+' — '+month+' ('+basis+')',provider:'BEA',impact,url:source,actual:{value:actual,source,metric},...(previous===undefined?{}:{previous:{value:previous,source,metric,note:'Prior period as reported in this release'}})});};
 for(const cells of rows.slice(header+1)){const [label,prior,actual]=cells,info=measures[label];if(!info)continue;if(cells.length!==3||seen.has(label))throw Error('Ambiguous measure');seen.add(label);add(...info,'month on month',number(actual),number(prior));}
 if(seen.size!==Object.keys(measures).length)throw Error('Incomplete measure table');
 const yoy=new RegExp('From the same month one year ago, the PCE price index for '+month+' (increased|decreased) (\\d+(?:\\.\\d+)?) percent\\s*\\.\\s*Excluding food and energy, the PCE price index (increased|decreased) (\\d+(?:\\.\\d+)?) percent from one year ago','i').exec(text);
 if(yoy){add('pce-price-yoy','PCE price index','High','year on year',number((yoy[1].toLowerCase()==='decreased'?'-':'')+yoy[2]));add('core-pce-price-yoy','Core PCE price index','High','year on year',number((yoy[3].toLowerCase()==='decreased'?'-':'')+yoy[4]));}
 return out;
}
export function enrichPce(events,rows,now){
 const out=[...events];for(const row of rows){if(Date.parse(row.utc)>now.getTime())continue;
  const matches=out.map((e,i)=>({e,i})).filter(({e})=>e.provider==='BEA'&&e.currency==='USD'&&e.name===row.name&&Date.parse(e.utc)===Date.parse(row.utc));
  const {series_key,reference,previousReference,...pub}=row;
  if(matches.length===1){const {e,i}=matches[0];if(!e.cancelled)out[i]={...e,...pub,previous:pub.previous??e.previous,scheduleUnconfirmed:false};}
  else if(!matches.length)out.push({...pub,scheduleUnconfirmed:false,cancelled:false});
 }
 return out;
}
export function archivePce(rows,observedAt=new Date()){
 return rows.flatMap(r=>['actual','previous'].filter(k=>r[k]).map(k=>({provider:'BEA',currency:'USD',series_key:r.series_key,reference_period:r.reference,release_stage:'initial',released_at:r.utc,observed_at:observedAt.toISOString(),value_kind:k,metric:r[k].metric,value_text:r[k].value,source_url:r.url,source_policy:'official_storage_authorized'})));
}

export function priorPceLink(currentRows,links){
 if(!currentRows.length)return null;
 const ref=currentRows[0].previousReference;
 if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(ref)||!currentRows.every(r=>r.previousReference===ref))return null;
 const [year,month]=ref.split('-'),suffix='/personal-income-and-outlays-'+months[Number(month)-1].toLowerCase()+'-'+year;
 const matches=[...new Set(links.filter(url=>{try{return new URL(urlOk(url)).pathname.toLowerCase().replace(/\/$/,'').endsWith(suffix)}catch{return false}}))];
 return matches.length===1?matches[0]:null;
}
export function comparePceVintages(current,prior){
 return current.map(row=>{
  const matches=prior.filter(p=>p.series_key===row.series_key&&p.reference===row.previousReference&&p.actual?.metric===row.actual?.metric&&Date.parse(p.utc)<Date.parse(row.utc));
  if(matches.length!==1)return row;
  const original=matches[0].actual;
  if(!row.previous)return {...row,previous:original};
  if(row.previous.value===original.value)return {...row,previous:original};
  return {...row,previous:original,revisedPrevious:{...row.previous,note:'Updated prior period as reported in the current release'}};
 });
}
