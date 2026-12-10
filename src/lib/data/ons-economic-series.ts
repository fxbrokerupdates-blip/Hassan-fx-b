// ONS v1 data API; historical monthly observations, not release vintages.
export const ONS_CPI_URL="https://api.beta.ons.gov.uk/v1/data?uri=/economy/inflationandpriceindices/timeseries/d7g7/mm23";
const monthNames=["JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"];
function monthNumber(x:unknown){
 if(typeof x!=="string")return null;
 if(/^(0[1-9]|1[0-2])$/.test(x))return x;
 const full=["JANUARY","FEBRUARY","MARCH","APRIL","MAY","JUNE","JULY","AUGUST","SEPTEMBER","OCTOBER","NOVEMBER","DECEMBER"];
 const upper=x.toUpperCase();
 const i=monthNames.includes(upper)?monthNames.indexOf(upper):full.indexOf(upper);
 return i<0?null:String(i+1).padStart(2,"0");
}
function obj(x:unknown):Record<string,unknown>{if(!x||typeof x!=="object"||Array.isArray(x))throw Error("Invalid ONS object");return x as Record<string,unknown>;}
export function parseOnsCpi(raw:string,now:Date){
 if(raw.length>2_000_000||!Number.isFinite(now.getTime()))throw Error("Invalid ONS response");
 const b=obj(JSON.parse(raw)),d=obj(b.description);
 if(String(d.cdid).toUpperCase()!=="D7G7"||String(d.datasetId).toUpperCase()!=="MM23"||!String(d.title).toUpperCase().includes("CPI ANNUAL RATE"))throw Error("Unexpected ONS series");
 if(!Array.isArray(b.months)||b.months.length<1||b.months.length>2000)throw Error("Invalid ONS monthly observations");
 const seen=new Set<string>(),rows:{period:string;value:number;status:null}[]=[];
 const latest=now.toISOString().slice(0,7);
 for(const item of b.months){
  const p=obj(item);
  const month=monthNumber(p.month);
  if(typeof p.year!=="string"||!/^\d{4}$/.test(p.year)||!month)throw Error("Invalid ONS period");
  const period=p.year+"-"+month;
  if(typeof p.date==="string"&&p.date!==p.year+" "+monthNames[Number(month)-1]&&p.date!==period)throw Error("Conflicting ONS date");
  if(seen.has(period)||period>latest)throw Error("Duplicate or future ONS period");
  seen.add(period);
  if(p.value===""||p.value===null||p.value==="..")continue;
  if(typeof p.value!=="string"||!/^-?\d+(?:\.\d+)?$/.test(p.value))throw Error("Invalid ONS value");
  const value=Number(p.value);
  if(!Number.isFinite(value)||value< -100||value>1000)throw Error("Invalid ONS inflation rate");
  rows.push({period,value,status:null});
 }
 if(!rows.length)throw Error("No ONS observations");
 return {provider:"ONS",series:"D7G7",source:ONS_CPI_URL,vintage:"latest-revisable",receivedAt:now.toISOString(),rows:rows.sort((a,b)=>a.period.localeCompare(b.period)).slice(-36)};
}
