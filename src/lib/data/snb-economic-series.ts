// SNB official daily policy rate: cube snbgwdzid, dimension D0=LZ.
// The source publishes dated observations, not a real-time announcement feed.
export const SNB_RATE_URL="https://data.snb.ch/api/cube/snbgwdzid/data/csv/en";
export function parseSnbRate(raw:string,now:Date){
 if(raw.length>5_000_000||!Number.isFinite(now.getTime()))throw Error("Invalid SNB response");
 const lines=raw.replace(/^\uFEFF/,"").split(/\r?\n/).filter(x=>x.trim());
 if(lines[0]!=='"CubeId";"snbgwdzid"'||!/^"PublishingDate";"\d{4}-\d{2}-\d{2} \d{2}:\d{2}"$/.test(lines[1]??""))throw Error("Unexpected SNB cube");
 const header=lines.indexOf('"Date";"D0";"Value"');
 if(header<2||lines.length>150000)throw Error("Invalid SNB header or size");
 const rows:{period:string;value:number;status:null}[]=[],seen=new Set<string>();
 const latest=now.toISOString().slice(0,10);
 for(const line of lines.slice(header+1)){
  const m=/^"(\d{4}-\d{2}-\d{2})";"([A-Z0-9]+)";(?:"([^"]*)"|([^;"]*))$/.exec(line);
  if(!m)throw Error("Unexpected SNB row format");
  if(m[2]!=="LZ")continue;
  const period=m[1],v=m[3]??m[4]??"";
  const ms=Date.parse(period+"T00:00:00Z");
  if(!Number.isFinite(ms)||new Date(ms).toISOString().slice(0,10)!==period||period>latest||seen.has(period))throw Error("Invalid SNB period");
  seen.add(period);
  if(v==="")continue;
  if(!/^-?\d+(?:\.\d+)?$/.test(v))throw Error("Invalid SNB value");
  const value=Number(v);if(!Number.isFinite(value)||value< -10||value>100)throw Error("SNB policy rate out of range");
  rows.push({period,value,status:null});
 }
 if(!rows.length)throw Error("No SNB policy rate observations");
 return {provider:"Swiss National Bank",series:"SNB-LZ",source:SNB_RATE_URL,receivedAt:now.toISOString(),vintage:"latest-revisable",rows:rows.sort((a,b)=>a.period.localeCompare(b.period)).slice(-60)};
}
