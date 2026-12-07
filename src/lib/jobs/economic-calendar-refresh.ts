import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {safeFetch} from "@/lib/news/ssrf";
import {parseBlsCalendar,parseBeaCalendar,BLS_FEED,BEA_FEED,type CalendarProvider} from "@/lib/data/bls-calendar";
export async function refreshOfficialCalendar(db:SupabaseClient,provider:CalendarProvider){
 try{
  const response=await safeFetch(provider==="BEA"?BEA_FEED:BLS_FEED,{timeoutMs:15000,maxBytes:2000000,headers:{Accept:"text/calendar"}});
  if(response.status!==200)throw Error("Calendar HTTP failure "+response.status);
  const events=provider==="BEA"?parseBeaCalendar(response.body):parseBlsCalendar(response.body);
  const {data,error}=await db.rpc("import_official_calendar",{p_provider:provider,p_events:events});
  if(error)throw Error("Calendar persistence failed");
  return {source:provider,received:events.length,changed:data};
 }catch{
  await db.rpc("record_official_calendar_failure",{p_provider:provider});
  throw Error("Official calendar collection failed; existing schedule retained");
 }
}
export async function refreshBlsCalendar(db:SupabaseClient){return refreshOfficialCalendar(db,"BLS");}
