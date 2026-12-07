import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {safeFetch} from "@/lib/news/ssrf";
import {parseBlsCalendar,BLS_FEED} from "@/lib/data/bls-calendar";
export async function refreshBlsCalendar(db:SupabaseClient){
 try{
  const response=await safeFetch(BLS_FEED,{timeoutMs:15000,maxBytes:2000000,headers:{Accept:"text/calendar"}});
  if(response.status!==200)throw Error("Calendar HTTP failure "+response.status);
  const events=parseBlsCalendar(response.body);
  const {data,error}=await db.rpc("import_bls_schedule",{p_events:events});
  if(error)throw Error("Calendar persistence failed");
  return {source:"BLS",received:events.length,changed:data};
 }catch{
  await db.rpc("record_bls_schedule_failure");
  throw Error("Official calendar collection failed; existing schedule retained");
 }
}