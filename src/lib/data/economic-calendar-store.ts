import "server-only";
import {createSupabasePublic} from "@/lib/supabase/server";
import {events} from "./economic-events";
import {BLS_FEED,mergeCollectedEvents,type CollectedEvent} from "./bls-calendar";
export async function loadEconomicCalendar(){
 const db=createSupabasePublic();
 if(!db)return {rows:events,lastSuccess:null,status:"Unavailable"};
 const [collection,health]=await Promise.all([db.from("economic_calendar_collected").select("uid,reference,name,event_date,event_utc,sequence,cancelled,impact").limit(500),db.from("economic_calendar_source_health").select("last_success,last_status").eq("source","BLS").maybeSingle()]);
 if(collection.error||health.error)return {rows:events,lastSuccess:null,status:"Unavailable"};
 const rows:CollectedEvent[]=(collection.data??[]).map(x=>({uid:x.uid,reference:x.reference,name:x.name,date:x.event_date,utc:x.event_utc,sequence:x.sequence,cancelled:x.cancelled,impact:x.impact,currency:"USD",provider:"BLS",url:BLS_FEED}));
 return {rows:mergeCollectedEvents(events,rows),lastSuccess:health.data?.last_success??null,status:health.data?.last_status??"Not collected"};
}