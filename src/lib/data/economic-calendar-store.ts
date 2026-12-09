import "server-only";
import {createSupabasePublic} from "@/lib/supabase/server";
import {events,type EconomicEvent} from "./economic-events";
import {createSupabaseAdmin} from "@/lib/supabase/admin";
import {mergeEmploymentResults,type EmploymentReleaseRow} from "./economic-employment-results";
import {mergeSecondaryCalendar} from "./economic-secondary-display";
import {BLS_FEED,BEA_FEED,mergeCollectedEvents,type CollectedEvent} from "./bls-calendar";
async function supplement(rows:EconomicEvent[]){
 const disabled={rows,secondaryStatus:"Unavailable",secondaryGenerated:null as string|null,secondaryAdded:0,secondaryMatched:0,secondaryHeld:0};
 const admin=createSupabaseAdmin();
 if(!admin)return disabled;
 const {data:job,error:jobError}=await admin.from("scheduled_jobs").select("enabled").eq("key","economic_secondary_refresh").maybeSingle();
 if(jobError||job?.enabled!==true)return {...disabled,secondaryStatus:jobError?"Unavailable":"Not activated"};
 const {data:cache,error}=await admin.from("economic_secondary_cache").select("generated_at,rows").eq("source","ShowMyTrades").maybeSingle();
 if(error||!cache)return {...disabled,secondaryStatus:"Awaiting first collection"};
 const now=new Date(),age=now.getTime()-Date.parse(cache.generated_at);
 if(!Number.isFinite(age)||age>30*60000||age< -60000)return {...disabled,secondaryStatus:"Stale",secondaryGenerated:cache.generated_at};
 const result=mergeSecondaryCalendar(rows,cache.rows,cache.generated_at,now);
 return {rows:result.rows,secondaryStatus:"Cached schedule",secondaryGenerated:cache.generated_at,secondaryAdded:result.added,secondaryMatched:result.matched,secondaryHeld:result.held};
}
export async function loadEconomicCalendar(){
 const db=createSupabasePublic();
 if(!db)return {...await supplement(events),lastSuccess:null,status:"Unavailable",beaStatus:"Unavailable",beaLastSuccess:null};
 const [collection,health]=await Promise.all([db.from("economic_calendar_collected").select("provider,uid,reference,name,event_date,event_utc,sequence,cancelled,impact").order("event_date",{ascending:false}).limit(1000),db.from("economic_calendar_source_health").select("source,last_success,last_status").in("source",["BLS","BEA"])]);
 if(collection.error||health.error)return {...await supplement(events),lastSuccess:null,status:"Unavailable",beaStatus:"Unavailable",beaLastSuccess:null};
 const rows:CollectedEvent[]=(collection.data??[]).map(x=>({uid:x.uid,reference:x.reference,name:x.name,date:x.event_date,utc:x.event_utc,sequence:x.sequence,cancelled:x.cancelled,impact:x.impact,currency:"USD",provider:x.provider,url:x.provider==="BEA"?BEA_FEED:BLS_FEED}));
 const official=mergeCollectedEvents(events,rows);
 const releases=await db.from("economic_employment_releases").select("release_date,reference_period,scheduled_utc,observed_at,payrolls,previous_payrolls,revised_previous,unemployment,source_url").order("release_date",{ascending:false}).limit(100);
 const enriched=releases.error?official:mergeEmploymentResults(official,(releases.data??[]) as EmploymentReleaseRow[],new Date());
 const bls=health.data?.find(x=>x.source==="BLS"),bea=health.data?.find(x=>x.source==="BEA");
 return {...await supplement(enriched),lastSuccess:bls?.last_success??null,status:bls?.last_status??"Not collected",beaStatus:bea?.last_status??"Not collected",beaLastSuccess:bea?.last_success??null};
}