import "server-only";
import {createSupabasePublic} from "@/lib/supabase/server";
import {events} from "./economic-events";
import {BLS_FEED,BEA_FEED,mergeCollectedEvents,type CollectedEvent} from "./bls-calendar";
export async function loadEconomicCalendar(){
 const db=createSupabasePublic();
 if(!db)return {rows:events,lastSuccess:null,status:"Unavailable",beaStatus:"Unavailable",beaLastSuccess:null};
 const [collection,health]=await Promise.all([db.from("economic_calendar_collected").select("provider,uid,reference,name,event_date,event_utc,sequence,cancelled,impact").order("event_date",{ascending:false}).limit(1000),db.from("economic_calendar_source_health").select("source,last_success,last_status").in("source",["BLS","BEA"])]);
 if(collection.error||health.error)return {rows:events,lastSuccess:null,status:"Unavailable",beaStatus:"Unavailable",beaLastSuccess:null};
 const rows:CollectedEvent[]=(collection.data??[]).map(x=>({uid:x.uid,reference:x.reference,name:x.name,date:x.event_date,utc:x.event_utc,sequence:x.sequence,cancelled:x.cancelled,impact:x.impact,currency:"USD",provider:x.provider,url:x.provider==="BEA"?BEA_FEED:BLS_FEED}));
 const bls=health.data?.find(x=>x.source==="BLS"),bea=health.data?.find(x=>x.source==="BEA");
 return {rows:mergeCollectedEvents(events,rows),lastSuccess:bls?.last_success??null,status:bls?.last_status??"Not collected",beaStatus:bea?.last_status??"Not collected",beaLastSuccess:bea?.last_success??null};
}