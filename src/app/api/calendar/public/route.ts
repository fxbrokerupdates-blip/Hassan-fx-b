import {NextRequest,NextResponse} from "next/server";
import {loadEconomicCalendar} from "@/lib/data/economic-calendar-store";
import {ECONOMIC_SCHEDULE_CHECKED,type EconomicEvent} from "@/lib/data/economic-events";
import {SMT_SOURCE_URL} from "@/lib/data/showmytrades-calendar";
export const dynamic="force-dynamic";
const origins=new Set(["https://forexbrokerupdates.com","https://www.forexbrokerupdates.com"]);
function cors(request:NextRequest){
 const origin=request.headers.get("origin");
 const headers:Record<string,string>={"Vary":"Origin","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
 if(origin&&origins.has(origin))headers["Access-Control-Allow-Origin"]=origin;
 return {allowed:!origin||origins.has(origin),headers};
}
function officialValue(v:EconomicEvent["actual"]){return v&&v.source!==SMT_SOURCE_URL&&v.source.startsWith("https://")?{value:v.value,source:v.source}:undefined;}
export async function GET(request:NextRequest){
 const c=cors(request);if(!c.allowed)return NextResponse.json({error:"Origin not allowed"},{status:403,headers:c.headers});
 try{
  const now=new Date(),data=await loadEconomicCalendar();
  // Public official schedule/result projection only. Never export the licensed secondary cache,
  // its result/forecast fields, raw provider identifiers, or any user/session data.
  const events=data.rows.filter(e=>!e.secondary&&e.provider!=="ShowMyTrades"&&e.url.startsWith("https://")).filter(e=>{const t=Date.parse(e.date);return Number.isFinite(t)&&t>=now.getTime()-31*86400000&&t<=now.getTime()+61*86400000;}).slice(0,1000).map(e=>({date:e.date,utc:e.utc,currency:e.currency,name:e.name,provider:e.provider,url:e.url,impact:e.impact,cancelled:!!e.cancelled,scheduleUnconfirmed:!!e.scheduleUnconfirmed,actual:e.actualSecondary?undefined:officialValue(e.actual),forecast:officialValue(e.forecast),previous:officialValue(e.previous),revisedPrevious:officialValue(e.revisedPrevious)}));
  return NextResponse.json({schema:1,generatedAt:now.toISOString(),scheduleChecked:ECONOMIC_SCHEDULE_CHECKED,sourceHealth:{BLS:{status:data.status,lastSuccess:data.lastSuccess},BEA:{status:data.beaStatus,lastSuccess:data.beaLastSuccess}},events},{headers:{...c.headers,"Cache-Control":"public, s-maxage=20, stale-while-revalidate=30"}});
 }catch{return NextResponse.json({error:"Calendar temporarily unavailable"},{status:503,headers:c.headers});}
}
export function OPTIONS(request:NextRequest){const c=cors(request);return new NextResponse(null,{status:c.allowed?204:403,headers:{...c.headers,"Access-Control-Allow-Methods":"GET, OPTIONS","Access-Control-Max-Age":"600"}});}
