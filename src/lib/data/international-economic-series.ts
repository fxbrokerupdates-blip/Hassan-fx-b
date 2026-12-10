// Historical observations only; do not infer announcement time or release vintage.
export const BOC_RATE_URL="https://www.bankofcanada.ca/valet/observations/V39079/json?recent=30";
export const EUROSTAT_HICP_URL="https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/prc_hicp_minr?lang=EN&freq=M&unit=RCH_A&coicop18=TOTAL&geo=EA21&sinceTimePeriod=2025-01";
function object(x:unknown):Record<string,unknown>{if(!x||typeof x!=="object"||Array.isArray(x))throw Error("Invalid source object");return x as Record<string,unknown>;}
export type OfficialObservation={period:string;value:number;status:string|null};
function day(s:unknown):s is string{return typeof s==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&Number.isFinite(Date.parse(s))&&new Date(s+"T00:00:00Z").toISOString().slice(0,10)===s;}
export function parseBocRate(raw:string,now:Date){
 if(raw.length>2_000_000)throw Error("Oversized source");
 const b=object(JSON.parse(raw)),detail=object(object(b.seriesDetail).V39079);
 if(!String(detail.label).toLowerCase().includes("overnight"))throw Error("Unexpected BoC series identity");
 if(!Array.isArray(b.observations)||!b.observations.length||b.observations.length>1000)throw Error("Invalid observations");
 const rows:OfficialObservation[]=[],seen=new Set<string>();
 for(const item of b.observations){
  const r=object(item),p=r.d;
  if(!day(p)||p>now.toISOString().slice(0,10)||seen.has(p))throw Error("Invalid BoC date");
  seen.add(p);
  const entry=object(r.V39079),v=entry.v;
  if(v===null||v==="")continue;
  if(typeof v!=="string"||!/^-?\d+(?:\.\d+)?$/.test(v))throw Error("Invalid BoC value");
  const value=Number(v);if(!Number.isFinite(value)||value< -10||value>100)throw Error("BoC rate out of range");
  rows.push({period:p,value,status:null});
 }
 if(!rows.length)throw Error("No BoC observations");
 return {provider:"Bank of Canada",series:"V39079",unit:"percent",source:BOC_RATE_URL,receivedAt:now.toISOString(),vintage:"latest-revisable",rows:rows.sort((a,b)=>a.period.localeCompare(b.period))};
}
export function parseEurostatHicp(raw:string,now:Date){
 if(raw.length>2_000_000)throw Error("Oversized source");
 const b=object(JSON.parse(raw)),dim=object(b.dimension);
 if(!Array.isArray(b.id)||!Array.isArray(b.size)||b.id.length!==b.size.length||new Set(b.id).size!==b.id.length)throw Error("Invalid Eurostat dimensions");
 const expected:Record<string,string>={freq:"M",unit:"RCH_A",coicop18:"TOTAL",geo:"EA21"};
 for(const [key,value] of Object.entries(expected)){
  const cat=object(object(dim[key]).category),index=object(cat.index),i=b.id.indexOf(key);
  if(i<0||b.size[i]!==1||Object.keys(index).length!==1||index[value]!==0)throw Error("Eurostat dimension mismatch: "+key);
 }
 if(b.id.length!==5||!b.id.includes("time"))throw Error("Unexpected Eurostat dimensions");
 const time=object(object(object(dim.time).category).index),n=b.size[b.id.indexOf("time")];
 if(!Number.isSafeInteger(n)||n<1||n>500||Object.keys(time).length!==n)throw Error("Invalid Eurostat time axis");
 const values=object(b.value),statuses=b.status===undefined?{}:object(b.status),seen=new Set<number>(),rows:OfficialObservation[]=[];
 for(const [period,i] of Object.entries(time)){
  if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(period)||period>now.toISOString().slice(0,7)||typeof i!=="number"||!Number.isSafeInteger(i)||i<0||i>=n||seen.has(i))throw Error("Invalid Eurostat period");
  seen.add(i);
  const v=values[String(i)];if(v===undefined||v===null)continue;
  if(typeof v!=="number"||!Number.isFinite(v)||v< -100||v>1000)throw Error("Invalid Eurostat rate");
  const status=statuses[String(i)];
  rows.push({period,value:v,status:typeof status==="string"?status:null});
 }
 if(!rows.length)throw Error("No Eurostat observations");
 return {provider:"Eurostat",series:"EA21-HICP",unit:"percent-yoy",source:EUROSTAT_HICP_URL,receivedAt:now.toISOString(),vintage:"latest-revisable",rows:rows.sort((a,b)=>a.period.localeCompare(b.period))};
}
