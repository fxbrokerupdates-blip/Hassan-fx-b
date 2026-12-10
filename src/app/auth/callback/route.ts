import { NextResponse, type NextRequest } from "next/server";
import { cookies } from "next/headers";
import { createSupabaseServer } from "@/lib/supabase/server";
import { safeNextPath } from "@/lib/utils";
import { configuredGoogleOAuthOrigin,eligibleGoogleLogin } from "@/lib/security/google-oauth";
import { recordServerEvent } from "@/lib/analytics/ingest";

/** Existing registered Google-account login only. Hosted activation remains gated
 * until provider-side new-user policy, identity linking and real login are reviewed. */
export async function GET(req: NextRequest) {
 const url=new URL(req.url),code=url.searchParams.get("code");
 const next=safeNextPath(url.searchParams.get("next"),"/dashboard");
 if(url.searchParams.get("flow")==="google"){
  const origin=configuredGoogleOAuthOrigin(),jar=await cookies();
  const nonce=jar.get("fxbu_google_login")?.value;
  jar.delete({name:"fxbu_google_login",path:"/auth/callback"});
  const fail=()=>NextResponse.redirect(new URL("/login?error=google_unavailable",origin??req.url));
  if(!origin||url.origin!==origin||!code||!nonce||nonce!==url.searchParams.get("nonce"))return fail();
  const supabase=await createSupabaseServer();
  const {data,error}=await supabase.auth.exchangeCodeForSession(code);
  const user=data.user;
  if(error||!user)return fail();
  const [{data:profile,error:profileError},{data:consents,error:consentError}]=await Promise.all([
   supabase.from("profiles").select("status,email_verified_at").eq("id",user.id).maybeSingle(),
   supabase.from("user_consents").select("consent_type,granted,created_at").eq("user_id",user.id).in("consent_type",["terms","privacy"]).order("created_at",{ascending:false})
  ]);
  const granted=(type:string)=>consents?.find(c=>c.consent_type===type)?.granted===true;
  if(profileError||consentError||!eligibleGoogleLogin({verified:!!user.email_confirmed_at&&!!profile?.email_verified_at,active:profile?.status==="active",googleIdentity:!!user.identities?.some(i=>i.provider==="google"),terms:granted("terms"),privacy:granted("privacy")})){
   await supabase.auth.signOut({scope:"local"});return fail();
  }
  await recordServerEvent(user.id,"login_success",{feature:"auth"});
  const {data:aal,error:aalError}=await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if(aalError){await supabase.auth.signOut({scope:"local"});return fail();}
  return NextResponse.redirect(new URL(aal?.nextLevel==="aal2"&&aal.currentLevel!=="aal2"?"/login/mfa?next="+encodeURIComponent(next):next,origin));
 }
 // Preserve the existing non-Google PKCE exchange for existing auth flows.
 if(code){
  const supabase=await createSupabaseServer();
  const {data,error}=await supabase.auth.exchangeCodeForSession(code);
  if(!error&&data.user){
   if(data.user.app_metadata?.provider==="google"||data.user.identities?.some(i=>i.provider==="google")){await supabase.auth.signOut({scope:"local"});}
   else return NextResponse.redirect(new URL(next,req.url));
  }
 }
 return NextResponse.redirect(new URL("/login?error=auth_callback",req.url));
}
