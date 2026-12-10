import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {emailTransportConfigured,isolatedEmailFixture,sendScheduledEmail,validRecipient} from "@/lib/jobs/email-transport";
type Claim={delivery_id:string;recipient:string;applicant_email:string;message:string;attempts:number};
const escapeHtml=(s:string)=>s.replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]??c));
const approvedRecipient=()=>isolatedEmailFixture()&&process.env.FX_IB_FORWARD_FIXTURE==="1"?"desktop-member@test.local":!isolatedEmailFixture()&&process.env.FX_IB_FORWARD_READY==="1"?process.env.FX_IB_FORWARD_APPROVED_RECIPIENT??"":"";
export async function dispatchIbForward(db:SupabaseClient){
 const recipient=approvedRecipient();
 if(!emailTransportConfigured()||!validRecipient(recipient))return {ib_forward_configured:false,ib_forward_sent:0};
 const {data,error}=await db.rpc("claim_ib_forward",{p_recipient:recipient,p_limit:4});
 if(error)throw Error("IB forwarding claim failed");
 let sent=0,retry=0,failed=0,suppressed=0;
 for(const c of (data??[]) as Claim[]){
  const allowed=await db.rpc("ib_forward_allowed",{p_delivery:c.delivery_id,p_recipient:recipient});
  if(allowed.error)throw Error("IB forwarding eligibility unavailable");
  let status="suppressed",code:number|null=null;
  if(allowed.data===true&&c.recipient===recipient){
   const result=await sendScheduledEmail({recipient,subject:"FX Broker Updates — consented partnership enquiry",key:"ib-forward/"+c.delivery_id,attempts:c.attempts,html:"<p>The applicant explicitly consented to sharing the following enquiry and reply address.</p><p>Reply address: "+escapeHtml(c.applicant_email)+"</p><p>"+escapeHtml(c.message).replace(/\n/g,"<br>")+"</p>"});
   status=result.status;code=result.code;
  }
  const now=Date.now();
  const outcome=await db.from("ib_forward_deliveries").update({status,response_status:code,finished_at:status==="retry"?null:new Date(now).toISOString(),next_attempt_at:new Date(now+Math.pow(2,c.attempts)*60000).toISOString()}).eq("id",c.delivery_id).eq("status","claimed").eq("attempts",c.attempts).select("id").single();
  if(outcome.error)throw Error("IB forwarding outcome persistence failed");
  if(status==="sent")sent++;else if(status==="retry")retry++;else if(status==="failed")failed++;else suppressed++;
 }
 return {ib_forward_configured:true,ib_forward_sent:sent,ib_forward_retry:retry,ib_forward_failed:failed,ib_forward_suppressed:suppressed};
}
