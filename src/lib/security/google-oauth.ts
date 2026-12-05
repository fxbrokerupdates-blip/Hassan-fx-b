import { databaseEnvironmentAllowed } from "@/lib/security/preview-isolation";
import { env } from "@/lib/env";

/** Explicit operator attestation, separate from email authentication readiness. */
export function googleOAuthOrigin(input:{enabled?:string;vercelEnv?:string;appEnv?:string;siteUrl:string;deploymentHost?:string;previewReady?:string;isolated:boolean}):string|null{
 if(input.enabled!=="1"||!input.isolated)return null;
 if(input.vercelEnv==="preview"||input.appEnv==="preview"){
  const host=input.deploymentHost??"";
  return input.previewReady==="1"&&/^[a-z0-9][a-z0-9-]*\.vercel\.app$/.test(host)?"https://"+host:null;
 }
 try{
  const url=new URL(input.siteUrl);
  if(url.origin!==input.siteUrl||url.username||url.password)return null;
  if(url.protocol==="https:"||(url.protocol==="http:"&&input.appEnv==="development"&&["localhost","127.0.0.1"].includes(url.hostname)))return url.origin;
 }catch{}
 return null;
}
export function configuredGoogleOAuthOrigin(){
 return googleOAuthOrigin({enabled:process.env.FX_GOOGLE_OAUTH_READY,vercelEnv:process.env.VERCEL_ENV,appEnv:env.appEnv,siteUrl:env.siteUrl,deploymentHost:process.env.VERCEL_URL,previewReady:process.env.FX_PREVIEW_GOOGLE_OAUTH_READY,isolated:databaseEnvironmentAllowed()});
}
export function eligibleGoogleLogin(input:{verified:boolean;active:boolean;googleIdentity:boolean;terms:boolean;privacy:boolean}){
 return input.verified&&input.active&&input.googleIdentity&&input.terms&&input.privacy;
}
