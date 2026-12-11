import "server-only";
import {sendNotification} from "web-push";
import type {SupabaseClient} from "@supabase/supabase-js";
import {pushConfig,validPushKeys} from "@/lib/push/config";
import {validPushEndpoint} from "@/lib/push/policy";
type Claim={delivery_id:string;subscription_id:string;endpoint:string;p256dh:string;auth_key:string};
/** Durable at-most-once claims. Ambiguous transport failures are not replayed. No raw provider errors in logs. */
export async function dispatchWebPush(db:SupabaseClient){
 const config=pushConfig();if(!config)return {web_push_configured:false,web_push_sent:0};
 const stale=await db.from("web_push_deliveries").update({status:"failed",finished_at:new Date().toISOString()}).eq("status","claimed").lt("claimed_at",new Date(Date.now()-300000).toISOString()).select("id");
 if(stale.error)throw Error("Web push claim cleanup failed");
 const {data,error}=await db.rpc("claim_web_push",{p_limit:20});if(error)throw Error("Web push claim failed");
 const claims=(data??[]) as Claim[];let sent=0,failed=0,invalid=0,suppressed=0;
 async function complete(c:Claim,status:string,response?:number){
  const {error}=await db.from("web_push_deliveries").update({status,response_status:response??null,finished_at:new Date().toISOString()}).eq("id",c.delivery_id).eq("status","claimed");
  if(error)throw Error("Web push delivery record failed");
 }
 for(let i=0;i<claims.length;i+=4){
  await Promise.all(claims.slice(i,i+4).map(async c=>{
   const allowed=await db.rpc("web_push_send_allowed",{p_delivery:c.delivery_id});
   if(allowed.error)throw Error("Web push eligibility check failed");
   if(!allowed.data){await complete(c,"suppressed");suppressed++;return;}
   if(!validPushEndpoint(c.endpoint)||!validPushKeys(c.p256dh,c.auth_key)){await complete(c,"invalid");const res=await db.from("web_push_subscriptions").delete().eq("id",c.subscription_id).eq("endpoint",c.endpoint).eq("p256dh",c.p256dh).eq("auth_key",c.auth_key);if(res.error)throw Error("Invalid push subscription cleanup failed");invalid++;return;}
   let status:number;
   try{
    const result=await sendNotification({endpoint:c.endpoint,keys:{p256dh:c.p256dh,auth:c.auth_key}},JSON.stringify({title:"FX Broker Updates",body:"You have a new update. Open your Notification Center.",url:"/dashboard/notifications",tag:c.delivery_id}),{TTL:300,urgency:"normal",timeout:5000,vapidDetails:config});status=result.statusCode;
   }catch(e){
    const code=(e as {statusCode?:number})?.statusCode;
    status=typeof code==="number"&&code>=100&&code<=599?code:0;
   }
   if(status>=200&&status<300){await complete(c,"sent",status);sent++;}
   else if(status===404||status===410){await complete(c,"invalid",status);const res=await db.from("web_push_subscriptions").delete().eq("id",c.subscription_id).eq("endpoint",c.endpoint).eq("p256dh",c.p256dh).eq("auth_key",c.auth_key);if(res.error)throw Error("Expired push subscription cleanup failed");invalid++;}
   else{await complete(c,"failed",status||undefined);failed++;}
  }));
 }
 return {web_push_configured:true,web_push_sent:sent,web_push_failed:failed,web_push_invalid:invalid,web_push_suppressed:suppressed,web_push_stale:stale.data?.length??0};
}
