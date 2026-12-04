import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {serverEnv} from "@/lib/server-env";
import {env} from "@/lib/env";
type Claim={delivery_id:string;recipient:string;attempts:number};
const fixture=()=>process.env.FX_ISOLATED_STACK==="1"&&process.env.FX_NOTIFICATION_EMAIL_FIXTURE==="1"&&env.supabaseUrl==="http://localhost:54321"&&env.siteUrl==="http://localhost:3100"&&!process.env.VERCEL_ENV;
export const notificationEmailConfigured=()=>fixture()||(env.appEnv==="production"&&(!process.env.VERCEL_ENV||process.env.VERCEL_ENV==="production")&&serverEnv.emailProvider==="resend"&&!!serverEnv.resendKey&&/^https:\/\/forexbrokerupdates\.com$/.test(env.siteUrl));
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
   if(!/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(c.recipient))status="failed";
   else if(fixture()&&c.recipient!=="desktop-member@test.local")status="suppressed";
   else{
    const endpoint=fixture()?"http://127.0.0.1:25254/emails":"https://api.resend.com/emails";
    try{
     const res=await fetch(endpoint,{method:"POST",redirect:"error",signal:AbortSignal.timeout(8000),headers:{"Content-Type":"application/json",Authorization:"Bearer "+(fixture()?"isolated-notification-fixture":serverEnv.resendKey),"Idempotency-Key":"notification/"+c.delivery_id},body:JSON.stringify({from:fixture()?"fixture-sender@test.local":serverEnv.emailFrom,to:[c.recipient],subject:"FX Broker Updates — new notification",html:'<p>You have a new update in your account.</p><p><a href="'+env.siteUrl+'/dashboard/notifications">Open Notification Center</a></p><p><a href="'+env.siteUrl+'/dashboard/settings#notifications">Manage email preferences</a></p>'})});
     code=res.status;status=res.ok?"sent":((code===408||code===429||code>=500)&&c.attempts<3?"retry":"failed");
    }catch{status=c.attempts<3?"retry":"failed";}
   }
  }
  const now=Date.now();
  const result=await db.from("notification_email_deliveries").update({status,response_status:code,finished_at:status==="retry"?null:new Date(now).toISOString(),next_attempt_at:new Date(now+Math.pow(2,c.attempts)*60000).toISOString()}).eq("id",c.delivery_id).eq("status","claimed").eq("attempts",c.attempts);
  if(result.error)throw Error("Notification email outcome persistence failed");
  if(status==="sent")sent++;else if(status==="retry")retry++;else if(status==="failed")failed++;else suppressed++;
 }
 return {notification_email_configured:true,notification_email_sent:sent,notification_email_retry:retry,notification_email_failed:failed,notification_email_suppressed:suppressed};
}
