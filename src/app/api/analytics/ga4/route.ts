import {z} from "zod";
import {ga4Config} from "@/lib/analytics/ga4-config";
import {ga4Payload} from "@/lib/analytics/ga4-policy";
import {error,parseBody} from "@/lib/security/http";
import {clientKey,rateLimit} from "@/lib/security/rate-limit";
import {getSiteConfig} from "@/lib/data/site";
const body=z.object({path:z.string().max(80),clientId:z.string().regex(/^\d{1,10}\.\d{1,10}$/),sessionId:z.number().int().positive().max(4294967295),consent:z.literal(true)}).strict();
export async function POST(req:Request){
 const config=ga4Config();
 if(!config||config.mode==="fixture")return error("Google Analytics not configured",503);
 if(req.headers.get("origin")!==config.origin||req.headers.get("sec-fetch-site")!=="same-origin")return error("Forbidden",403);
 if(!(await getSiteConfig()).settings["analytics.tracking"].enabled)return error("Analytics unavailable",503);
 const {data}=await parseBody(req,body,500);
 if(!data)return error("Invalid analytics event",400);
 const payload=ga4Payload(config.origin,data.path,data.clientId,data.sessionId,config.mode==="debug");
 if(!payload)return error("Invalid public route",400);
 if(!await rateLimit("ga4:"+clientKey(req),60,30))return error("Rate limit",429);
 try{
  const endpoint=new URL("https://www.google-analytics.com/mp/collect");
  endpoint.searchParams.set("measurement_id",config.id);endpoint.searchParams.set("api_secret",config.secret);
  const result=await fetch(endpoint,{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify(payload),signal:AbortSignal.timeout(5000),redirect:"error",cache:"no-store"});
  // 2xx means HTTP transport only, not proof of reporting or DebugView.
  if(result.ok)return new Response(null,{status:204,headers:{"Cache-Control":"no-store"}});
 }catch{/* Never log provider URL, credentials or event payload. */}
 return error("Analytics delivery unavailable",503);
}
