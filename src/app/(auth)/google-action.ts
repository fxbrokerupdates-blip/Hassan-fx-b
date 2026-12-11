"use server";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { randomBytes } from "node:crypto";
import { createSupabaseServer } from "@/lib/supabase/server";
import { env,isSupabaseConfigured } from "@/lib/env";
import { configuredGoogleOAuthOrigin } from "@/lib/security/google-oauth";
import { safeNextPath } from "@/lib/utils";
import { rateLimit } from "@/lib/security/rate-limit";
import { headers } from "next/headers";
import { createHash } from "node:crypto";

export async function beginGoogleLogin(form:FormData){
 const origin=configuredGoogleOAuthOrigin();
 if(!origin||!isSupabaseConfigured)redirect("/login?error=google_unavailable");
 const h=await headers();
 const ip=(h.get("x-forwarded-for")?.split(",")[0]??"unknown").trim();
 const key=createHash("sha256").update((process.env.CRON_SECRET??"fxbu")+":"+new Date().toISOString().slice(0,10)+":"+ip).digest("hex");
 if(!await rateLimit("google-login:"+key,900,10))redirect("/login?error=google_unavailable");
 const nonce=randomBytes(24).toString("hex");
 const jar=await cookies();
 jar.set("fxbu_google_login",nonce,{httpOnly:true,sameSite:"lax",secure:origin.startsWith("https:"),path:"/auth/callback",maxAge:600});
 const next=safeNextPath(form.get("next")?.toString(),"/dashboard");
 const callback=new URL("/auth/callback",origin);
 callback.searchParams.set("flow","google");
 callback.searchParams.set("nonce",nonce);
 callback.searchParams.set("next",next);
 const supabase=await createSupabaseServer();
 const {data,error}=await supabase.auth.signInWithOAuth({provider:"google",options:{redirectTo:callback.toString(),skipBrowserRedirect:true,queryParams:{prompt:"select_account"}}});
 if(error||!data.url)redirect("/login?error=google_unavailable");
 // Supabase starts the provider handshake; never redirect to an arbitrary URL.
 const destination=new URL(data.url);
 if(destination.origin!==new URL(env.supabaseUrl).origin||destination.pathname!=="/auth/v1/authorize")redirect("/login?error=google_unavailable");
 redirect(destination.toString());
}
