import "server-only";
import {env} from "@/lib/env";
import {databaseEnvironmentAllowed} from "@/lib/security/preview-isolation";
import {ga4Mode} from "./ga4-policy";
export function ga4Config(){
 return ga4Mode({vercel:process.env.VERCEL_ENV,app:env.appEnv,origin:env.siteUrl,id:process.env.NEXT_PUBLIC_GA_MEASUREMENT_ID,secret:process.env.GA4_API_SECRET,ready:process.env.FX_GA4_PRODUCTION_READY,previewReady:process.env.FX_GA4_PREVIEW_READY,previewHost:process.env.VERCEL_URL,testId:process.env.GA4_TEST_MEASUREMENT_ID,testSecret:process.env.GA4_TEST_API_SECRET,isolated:databaseEnvironmentAllowed(),fixture:process.env.FX_ISOLATED_STACK==="1"&&process.env.FX_GA4_BROWSER_FIXTURE==="1"&&env.supabaseUrl==="http://localhost:54321"});
}
