import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {fetchEmploymentRelease} from "@/lib/jobs/bls-employment-release";
import {BLS_FEED} from "@/lib/data/bls-calendar";
import {dueEmploymentRelease} from "@/lib/data/economic-employment-results";
export async function refreshEmploymentResults(db:SupabaseClient,now=new Date()){
 const {data:job,error:jobError}=await db.from("scheduled_jobs").select("enabled").eq("key","economic_employment_release").maybeSingle();
 if(jobError||job?.enabled!==true)throw Error("Official employment collector not activated");
 const [health,collection]=await Promise.all([
  db.from("economic_calendar_source_health").select("last_success,last_status").eq("source","BLS").maybeSingle(),
  db.from("economic_calendar_collected").select("reference,name,event_date,event_utc,cancelled,impact").eq("provider","BLS").gte("event_utc",new Date(now.getTime()-24*3600000).toISOString()).lte("event_utc",now.toISOString()).limit(100)
 ]);
 if(health.error||collection.error)throw Error("Official schedule unavailable");
 const due=dueEmploymentRelease((collection.data??[]).map(e=>({reference:e.reference,name:e.name,date:e.event_date,utc:e.event_utc,cancelled:e.cancelled,impact:e.impact,currency:"USD",provider:"BLS",url:BLS_FEED})),health.data?.last_status==="success"?health.data.last_success:null,now);
 if(!due)return {status:"no-confirmed-due-release"};
 const {data:existing,error}=await db.from("economic_employment_releases").select("release_date").eq("release_date",due.date).maybeSingle();
 if(error)throw Error("Employment release archive unavailable");
 if(existing)return {status:"already-recorded"};
 const result=await fetchEmploymentRelease(due.date,due.reference,due.utc);
 const {error:insertError}=await db.from("economic_employment_releases").insert({release_date:due.date,reference_period:due.reference+"-01",scheduled_utc:due.utc,payrolls:result.actual,previous_payrolls:result.previous,revised_previous:result.revisedPrevious,unemployment:result.unemployment,source_url:result.source});
 if(insertError)throw Error("Official employment result storage failed");
 return {status:"stored",reference:due.reference};
}
