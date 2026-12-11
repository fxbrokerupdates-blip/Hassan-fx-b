// Daily target observations, not the original policy announcement vintage.
export const RBA_TARGET_URL="https://www.rba.gov.au/statistics/tables/csv/f1-data.csv";
function splitCsv(line:string){
 const fields:string[]=[];let field="",quoted=false;
 for(let i=0;i<line.length;i++){
  const ch=line[i];if(ch==='"'){if(quoted&&line[i+1]==='"'){field+='"';i++;}else quoted=!quoted;}
  else if(ch===","&&!quoted){fields.push(field.trim());field="";}else field+=ch;
 }
 if(quoted)throw Error("Invalid CSV quoting");fields.push(field.trim());return fields;
}
export function parseRbaTarget(raw:string,now:Date){
 if(raw.length>3_000_000||!Number.isFinite(now.getTime()))throw Error("Invalid RBA response");
 const lines=raw.replace(/^\uFEFF/,"").split(/\r?\n/).filter(x=>x.trim()).map(splitCsv);
 const header=lines.findIndex(r=>r[0].toLowerCase()==="series id");
 if(header<0)throw Error("Missing RBA series header");
 const index=lines[header].indexOf("FIRMMCRTD");
 if(index<1||lines[header].lastIndexOf("FIRMMCRTD")!==index)throw Error("Missing unique cash rate target series");
 const rows:{period:string;value:number;status:null}[]=[],seen=new Set<string>();
 for(const row of lines.slice(header+1)){
  const d=row[0];const match=d.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/);
  let period=match?match[3]+"-"+match[2].padStart(2,"0")+"-"+match[1].padStart(2,"0"):d;
  if(!/^\d{4}-\d{2}-\d{2}$/.test(period)){
   const iso=d.match(/^(\d{1,2})[ -]([A-Za-z]{3})[ -](\d{4})$/);
   if(!iso)throw Error("Invalid RBA date: "+d.slice(0,30));
   const m=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"].indexOf(iso[2].toLowerCase());
   if(m<0)throw Error("Invalid RBA month");
   period=iso[3]+"-"+String(m+1).padStart(2,"0")+"-"+iso[1].padStart(2,"0");
  }
  const ms=Date.parse(period+"T00:00:00Z");
  if(!Number.isFinite(ms)||new Date(ms).toISOString().slice(0,10)!==period||period>now.toISOString().slice(0,10)||seen.has(period))throw Error("Invalid or duplicate RBA observation date");
  seen.add(period);
  const text=row[index];if(text===undefined)throw Error("Missing RBA column");if(!text||text==="-")continue;
  if(!/^-?\d+(?:\.\d+)?$/.test(text))throw Error("Invalid RBA numeric value");
  const value=Number(text);if(!Number.isFinite(value)||value< -10||value>100)throw Error("Invalid rate");
  rows.push({period,value,status:null});
 }
 if(!rows.length)throw Error("No RBA cash target observations");
 return {provider:"Reserve Bank of Australia",series:"FIRMMCRTD",source:RBA_TARGET_URL,receivedAt:now.toISOString(),vintage:"latest-revisable",rows:rows.sort((a,b)=>a.period.localeCompare(b.period)).slice(-60)};
}
