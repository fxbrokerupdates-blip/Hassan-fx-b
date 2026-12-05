import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {emailTransportConfigured,sendScheduledEmail} from "@/lib/jobs/email-transport";
import {env} from "@/lib/env";
type Claim={delivery_id:string;recipient:string;attempts:number};
export const notificationEmailConfigured=emailTransportConfigured;
/** Generic, privacy-preserving emails. Resend idempotency window exceeds the bounded 12h retry lifetime. */
export async function dispatchNotificationEmail(db:SupabaseClient){
 if(!notificationEmailConfigured())return {notification_email_configured:false,notification_email_sent:0};
 const {data,error}=await db.rpc("claim_notification_email",{p_limit:8});if(error)throw Error("Notification email claim failed");
 let sent=0,retry=0,failed=0,suppressed=0;
 for(const c of (data??[]) as Claim[]){
  const allowed=await db.rpc("notification_email_allowed",{p_delivery:c.delivery_id});
  if(allowed.error)throw Error("Notification email eligibility unavailable");
  let status="suppressed",code:number|null=null;
  if(allowed.data){
   const result=await sendScheduledEmail({recipient:c.recipient,attempts:c.attempts,key:"notification/"+c.delivery_id,subject:"FX Broker Updates — new notification",html:'<p>You have a new update in your account.</p><p><a href="'+env.siteUrl+'/dashboard/notifications">Open Notification Center</a></p><p><a href="'+env.siteUrl+'/dashboard/settings#notifications">Manage email preferences</a></p>'});
   status=result.status;code=result.code;
  }
  const now=Date.now();
  const result=await db.from("notification_email_deliveries").update({status,response_status:code,finished_at:status==="retry"?null:new Date(now).toISOString(),next_attempt_at:new Date(now+Math.pow(2,c.attempts)*60000).toISOString()}).eq("id",c.delivery_id).eq("status","claimed").eq("attempts",c.attempts);
  if(result.error)throw Error("Notification email outcome persistence failed");
  if(status==="sent")sent++;else if(status==="retry")retry++;else if(status==="failed")failed++;else suppressed++;
 }
 return {notification_email_configured:true,notification_email_sent:sent,notification_email_retry:retry,notification_email_failed:failed,notification_email_suppressed:suppressed};
}
