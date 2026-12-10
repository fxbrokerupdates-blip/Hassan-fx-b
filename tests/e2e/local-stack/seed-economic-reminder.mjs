// Only changes the disposable CI checkout before build; never a runtime switch.
import fs from "node:fs";
if(process.env.FX_ISOLATED_STACK!=="1"||process.env.NEXT_PUBLIC_SUPABASE_URL!=="http://localhost:54321")throw Error("isolated fixture required");
const file="src/lib/data/economic-events.ts";let src=fs.readFileSync(file,"utf8");
const now=new Date(),due=new Date(now.getTime()+25*60000).toISOString();
const record={date:due.slice(0,10),utc:due,currency:"USD",name:"Isolated scheduled release fixture",provider:"Fixture",url:"https://example.invalid",impact:"High"};
src=src.replace(/export const ECONOMIC_SCHEDULE_CHECKED="[^"]+";/,'export const ECONOMIC_SCHEDULE_CHECKED="'+now.toISOString().slice(0,10)+'";').replace("export const events:EconomicEvent[]=[","export const events:EconomicEvent[]=["+JSON.stringify(record)+","+JSON.stringify({...record,name:"Isolated personal release fixture",impact:"Medium"})+",");
fs.writeFileSync(file,src);
