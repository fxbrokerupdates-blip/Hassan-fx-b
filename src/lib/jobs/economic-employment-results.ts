import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {fetchEmploymentRelease} from "@/lib/jobs/bls-employment-release";
import {events} from "@/lib/data/economic-events";
import {employmentReleaseIdentity} from "@/lib/data/economic-employment-results";
export async function refreshEmploymentResults(db:SupabaseClient,now=new Date()){
 const {data:job,error:jobError}=await db.from("scheduled_jobs").select("enabled").eq("key","economic_employment_release").maybeSingle();
 if(jobError||job?.enabled!==true)throw Error("Official employment collector not activated");
 const due=events.flatMap(e=>{
  const identity=employmentReleaseIdentity(e);
  if(!identity||!e.utc||e.cancelled||e.scheduleUnconfirmed)return [];
  const t=Date.parse(e.utc);
  return t<=now.getTime()&&t>=now.getTime()-24*3600000?[{...identity,utc:e.utc}]:[];
 }).sort((a,b)=>b.utc.localeCompare(a.utc))[0];
 if(!due)return {status:"no-confirmed-due-release"};
 const {data:existing,error}=await db.from("economic_employment_releases").select("release_date").eq("release_date",due.date).maybeSingle();
 if(error)throw Error("Employment release archive unavailable");
 if(existing)return {status:"already-recorded"};
 const result=await fetchEmploymentRelease(due.date,due.reference,due.utc);
 const {error:insertError}=await db.from("economic_employment_releases").insert({release_date:due.date,reference_period:due.reference+"-01",scheduled_utc:due.utc,payrolls:result.actual,previous_payrolls:result.previous,revised_previous:result.revisedPrevious,unemployment:result.unemployment,source_url:result.source});
 if(insertError)throw Error("Official employment result storage failed");
 return {status:"stored",reference:due.reference};
}
