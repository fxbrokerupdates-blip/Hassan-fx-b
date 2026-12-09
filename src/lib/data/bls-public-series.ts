// BLS public v1 series: current/revisable observations, NOT release vintages.
export const BLS_SERIES={
 CPI:"CUUR0000SA0",CORE_CPI:"CUUR0000SA0L1E",PPI:"WPUFD4",
 PAYROLLS:"CES0000000001",UNEMPLOYMENT:"LNS14000000"
} as const;
export type BlsSeries=keyof typeof BLS_SERIES;
export const BLS_DAILY_QUERY_LIMIT=25;
export function seriesUrl(key:BlsSeries){return "https://api.bls.gov/publicAPI/v1/timeseries/data/"+BLS_SERIES[key];}
function obj(x:unknown):Record<string,unknown>{if(!x||typeof x!=="object"||Array.isArray(x))throw Error("Invalid BLS object");return x as Record<string,unknown>;}
export function parseBlsSeries(raw:string,key:BlsSeries,receivedAt:Date){
 if(raw.length>2_000_000||!Number.isFinite(receivedAt.getTime()))throw Error("Invalid BLS response");
 const body=obj(JSON.parse(raw));
 if(body.status!=="REQUEST_SUCCEEDED")throw Error("BLS request unsuccessful");
 const series=obj(body.Results).series;
 if(!Array.isArray(series)||series.length!==1)throw Error("Unexpected BLS series count");
 const s=obj(series[0]);
 if(s.seriesID!==BLS_SERIES[key]||!Array.isArray(s.data)||!s.data.length||s.data.length>150)throw Error("Unexpected BLS series identity");
 const seen=new Set<string>();
 const rows:{period:string;value:number;preliminary:boolean}[]=[];
 for(const item of s.data){
  const p=obj(item);
  if(p.period==="M13")continue;
  if(typeof p.year!=="string"||!/^\d{4}$/.test(p.year)||typeof p.period!=="string"||!/^M(0[1-9]|1[0-2])$/.test(p.period))throw Error("Invalid monthly period");
  const period=p.year+"-"+p.period.slice(1);
  if(seen.has(period)||period>receivedAt.toISOString().slice(0,7))throw Error("Duplicate or future observation");
  seen.add(period);
  if(p.value==="-")continue;
  if(typeof p.value!=="string"||!/^-?\d+(?:\.\d+)?$/.test(p.value))throw Error("Invalid BLS numeric value");
  const value=Number(p.value);
  if(!Number.isFinite(value)||value<0||key==="UNEMPLOYMENT"&&value>100)throw Error("BLS value out of range");
  const preliminary=Array.isArray(p.footnotes)&&p.footnotes.some(f=>f&&typeof f==="object"&&("code" in f&&f.code==="P"||"text" in f&&typeof f.text==="string"&&/preliminary/i.test(f.text)));
  rows.push({period,value,preliminary});
 }
 if(!rows.length)throw Error("No BLS observations");
 return {series:key,source:seriesUrl(key),receivedAt:receivedAt.toISOString(),vintage:"latest-revisable" as const,rows:rows.sort((a,b)=>a.period.localeCompare(b.period))};
}
export function deriveBlsLatest(snapshot:ReturnType<typeof parseBlsSeries>,period:string){
 if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(period))throw Error("Invalid requested period");
 const current=snapshot.rows.find(r=>r.period===period);
 if(!current)return null;
 const [year,month]=period.split("-").map(Number);
 const offset=snapshot.series==="PAYROLLS"?1:12;
 const priorPeriod=new Date(Date.UTC(year,month-1-offset,1)).toISOString().slice(0,7);
 const prior=snapshot.rows.find(r=>r.period===priorPeriod);
 if(snapshot.series==="UNEMPLOYMENT")return {period,value:current.value,unit:"percent",vintage:snapshot.vintage};
 if(!prior||prior.value===0)return null;
 const value=snapshot.series==="PAYROLLS"?Math.round((current.value-prior.value)*1000):Math.round((current.value/prior.value-1)*1000)/10;
 return {period,value,unit:snapshot.series==="PAYROLLS"?"jobs":"percent-yoy",vintage:snapshot.vintage};
}
