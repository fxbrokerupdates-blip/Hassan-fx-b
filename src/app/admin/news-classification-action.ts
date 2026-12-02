"use server";
import {assertPermission} from "@/lib/auth";
import {createSupabaseAdmin} from "@/lib/supabase/admin";
import {createSupabaseServer} from "@/lib/supabase/server";
import {getAiSettings} from "@/lib/ai/service";
import {callProvider,isProviderConfigured} from "@/lib/ai/providers";
import {classificationMaterialAllowed,classificationPrompt,parseNewsSuggestion,type AiNewsSuggestion} from "@/lib/news/ai-classification";

export async function suggestNewsClassificationAction(id:string):Promise<{suggestion?:AiNewsSuggestion;error?:string}>{
 const viewer=await assertPermission("news.edit");
 await assertPermission("ai.use_admin");
 if(!/^[0-9a-f-]{36}$/i.test(id))return {error:"Invalid article"};
 const db=createSupabaseAdmin();
 if(!db)return {error:"AI service unavailable"};
 const {data:config,error:cfgError}=await db.from("website_settings").select("value").eq("key","news.pipeline").maybeSingle();
 const cfg=(config?.value??{}) as {ai_classification_enabled?:boolean;ai_classification_sources?:string[]};
 if(cfgError||cfg.ai_classification_enabled!==true)return {error:"AI classification is disabled. Use rule-based classification or enable the reviewed free-provider setting."};
 const reader=await createSupabaseServer();
 const {data:article,error:readError}=await reader.from("news_articles").select("title,summary,source_id,content_origin,is_sample").eq("id",id).maybeSingle();
 if(readError||!article||article.is_sample)return {error:"Article not available for classification"};
 const allowed=Array.isArray(cfg.ai_classification_sources)?cfg.ai_classification_sources:[];
 let permitted=false;
 if(article.source_id){
  const {data,error}=await db.from("news_sources").select("collection_permitted").eq("id",article.source_id).maybeSingle();
  permitted=!error&&data?.collection_permitted===true;
 }
 if(!classificationMaterialAllowed(article,allowed,permitted))return {error:"AI processing permission has not been recorded for this source."};
 const ai=await getAiSettings();
 if(!ai?.enabled||ai.active_provider!=="gemini"||!isProviderConfigured("gemini")||Number(ai.cost_input_per_million)!==0||Number(ai.cost_output_per_million)!==0)return {error:"A configured, explicitly approved zero-cost Gemini profile is required. No paid fallback is used."};
 const {data:q,error:quotaError}=await db.rpc("ai_quota_status",{p_user:viewer.id});
 if(quotaError||!q||q.allowed!==true)return {error:"AI quota unavailable or reached"};
 // Fail closed on shared database limiter errors. This cap is additional to the existing quota.
 const {data:allowedCall,error:limitError}=await db.rpc("rate_limit_hit",{p_key:"news-classification:"+new Date().toISOString().slice(0,10),p_window_seconds:86400,p_max:10});
 if(limitError||!allowedCall)return {error:"Daily classification limit reached or unavailable"};
 const started=Date.now();
 try{
  const prompt=classificationPrompt(article.title,article.summary??"");
  const result=await callProvider("gemini",{...prompt,model:ai.model,temperature:0,maxTokens:256,timeoutMs:Math.min(ai.timeout_ms,15000)},{userId:viewer.id,enforceUserLimit:true});
  const suggestion=parseNewsSuggestion(result.text.trim());
  const {error:logError}=await db.from("ai_usage_logs").insert({user_id:viewer.id,feature:"news_classification",provider:"gemini",model:ai.model,status:suggestion?"success":"failed",error_code:suggestion?null:"invalid_classification",input_tokens:result.inputTokens??null,output_tokens:result.outputTokens??null,latency_ms:Date.now()-started});
  if(logError)return {error:"AI result could not be logged"};
  return suggestion?{suggestion}:{error:"Provider response was not a valid classification. No article was changed."};
 }catch{
  await db.from("ai_usage_logs").insert({user_id:viewer.id,feature:"news_classification",provider:"gemini",model:ai.model,status:"failed",error_code:"classification_failed",latency_ms:Date.now()-started});
  return {error:"AI classification unavailable. No article was changed."};
 }
}
