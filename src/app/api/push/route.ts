import {z} from "zod";
import {getViewer} from "@/lib/auth";
import {createSupabaseAdmin} from "@/lib/supabase/admin";
import {json,error,parseBody,sameOrigin} from "@/lib/security/http";
import {rateLimit} from "@/lib/security/rate-limit";
import {memberFeatureEnabled} from "@/lib/features";
import {pushConfig,validPushKeys} from "@/lib/push/config";
import {validPushEndpoint} from "@/lib/push/policy";
const Body=z.discriminatedUnion("action",[z.object({action:z.literal("register"),endpoint:z.string().max(2048),p256dh:z.string().max(100),auth:z.string().max(30)}),z.object({action:z.literal("remove"),endpoint:z.string().max(2048)}),z.object({action:z.literal("all")})]);
export async function GET(){
 const viewer=await getViewer();if(!viewer)return error("Please sign in",401);
 const db=createSupabaseAdmin(),config=pushConfig();
 if(!db)return json({available:false,count:0,reason:"service_unavailable"});
 if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at)return json({available:false,count:0,reason:"account_ineligible"});
 const {count,error:failure}=await db.from("web_push_subscriptions").select("id",{count:"exact",head:true}).eq("user_id",viewer.id);
 if(failure)return json({available:false,count:0,reason:"storage_unavailable"});
 const allowed=await memberFeatureEnabled("notifications");
 return json({available:!!config&&allowed,publicKey:config&&allowed?config.publicKey:null,count:count??0,reason:!allowed?"feature_disabled":!config?"vapid_unconfigured":null});
}
export async function POST(req:Request){
 if(!req.headers.get("origin")||!sameOrigin(req))return error("Forbidden",403);
 const viewer=await getViewer();if(!viewer)return error("Please sign in",401);
 const db=createSupabaseAdmin();if(!db)return error("Browser push unavailable",503);
 if(!await rateLimit("push:"+viewer.id,60,12))return error("Too many requests",429);
 const {data,error:invalid}=await parseBody(req,Body,4096);if(!data)return error(invalid??"Invalid request");
 if(data.action==="register"){
  if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at||!await memberFeatureEnabled("notifications"))return error("Active verified account required",403);
  if(!pushConfig())return error("Browser push unavailable",503);
  if(!validPushEndpoint(data.endpoint)||!validPushKeys(data.p256dh,data.auth))return error("Unsupported or invalid browser subscription",400);
  const result=await db.rpc("register_web_push",{p_user:viewer.id,p_endpoint:data.endpoint,p_p256dh:data.p256dh,p_auth:data.auth});
  if(result.error||!result.data)return error("Could not register this browser. Disable the previous subscription or try another browser.",409);
 }else{
  if(data.action==="remove"&&!validPushEndpoint(data.endpoint))return error("Invalid subscription");
  const result=await db.rpc("unregister_web_push",{p_user:viewer.id,p_endpoint:data.action==="remove"?data.endpoint:null,p_all:data.action==="all"});
  if(result.error||!result.data)return error("Could not disable browser push",500);
 }
 return json({ok:true});
}
