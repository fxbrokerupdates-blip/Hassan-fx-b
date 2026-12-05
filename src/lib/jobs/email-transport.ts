import "server-only";
import {serverEnv} from "@/lib/server-env";
import {env} from "@/lib/env";
export const isolatedEmailFixture=()=>process.env.FX_ISOLATED_STACK==="1"&&process.env.FX_NOTIFICATION_EMAIL_FIXTURE==="1"&&env.supabaseUrl==="http://localhost:54321"&&env.siteUrl==="http://localhost:3100"&&!process.env.VERCEL_ENV;
export const emailTransportConfigured=()=>isolatedEmailFixture()||(env.appEnv==="production"&&(!process.env.VERCEL_ENV||process.env.VERCEL_ENV==="production")&&serverEnv.emailProvider==="resend"&&!!serverEnv.resendKey&&/^https:\/\/forexbrokerupdates\.com$/.test(env.siteUrl));
export const validRecipient=(v:string)=>/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(v);
export async function sendScheduledEmail(input:{recipient:string;subject:string;html:string;key:string;attempts:number}){
 if(!validRecipient(input.recipient))return {status:"failed",code:null};
 if(!emailTransportConfigured()||(isolatedEmailFixture()&&input.recipient!=="desktop-member@test.local"))return {status:"suppressed",code:null};
 try{
  const res=await fetch(isolatedEmailFixture()?"http://127.0.0.1:25254/emails":"https://api.resend.com/emails",{method:"POST",redirect:"error",signal:AbortSignal.timeout(8000),headers:{"Content-Type":"application/json",Authorization:"Bearer "+(isolatedEmailFixture()?"isolated-notification-fixture":serverEnv.resendKey),"Idempotency-Key":input.key},body:JSON.stringify({from:isolatedEmailFixture()?"fixture-sender@test.local":serverEnv.emailFrom,to:[input.recipient],subject:input.subject,html:input.html})});
  const code=res.status;return {code,status:res.ok?"sent":((code===408||code===429||code>=500)&&input.attempts<3?"retry":"failed")};
 }catch{return {code:null,status:input.attempts<3?"retry":"failed"};}
}
