import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {getAiSettings} from "@/lib/ai/service";
import {callProvider,isProviderConfigured} from "@/lib/ai/providers";
import {buildSystemPrompt,buildUserPrompt} from "@/lib/ai/prompt-builder";
import {selectNewsDrafts,safeDraftBody,type DraftArticle,type DraftSource,type DraftInput} from "@/lib/news/ai-draft-policy";
import {truncate} from "@/lib/utils";

/** Explicitly opted-in editorial drafts only. Provider calls retain central atomic quota. */
export async function runNewsDrafts(db:SupabaseClient,flags:{market:boolean;broker:boolean},now=new Date()){
 if(!flags.market&&!flags.broker)return {news_drafts:0};
 const {data:sourceRows,error:sourceError}=await db.from("news_sources").select("id,name,feed_url,broker_id,enabled,trusted,collection_permitted,ai_derivatives_permitted").eq("enabled",true).eq("trusted",true).eq("collection_permitted",true).eq("ai_derivatives_permitted",true).order("id").limit(200);
 if(sourceError)throw new Error("AI draft source permissions unavailable");
 const sources=new Map<string,DraftSource>((sourceRows??[]).map(s=>[s.id,s as DraftSource]));
 if(!sources.size)return {news_drafts:0,news_draft_skip:"no explicitly licensed sources"};
 const {data:articles,error:articleError}=await db.from("news_articles").select("id,title,summary,source_id,broker_id,news_type,market,status,content_origin,is_sample,needs_review_reason,original_url,original_published_at,published_at").in("source_id",[...sources.keys()]).eq("status","published").eq("is_sample",false).eq("content_origin","source_excerpt").gte("original_published_at",new Date(now.getTime()-48*3600000).toISOString()).order("original_published_at",{ascending:false}).limit(60);
 if(articleError)throw new Error("AI draft source articles unavailable");
 const input:DraftInput[]=[];
 for(const raw of articles??[]){const article=raw as DraftArticle;const source=article.source_id?sources.get(article.source_id):null;if(source)input.push({article,source});}
 const brokerIds=[...new Set(input.flatMap(x=>x.article.broker_id?[x.article.broker_id]:[]))];
 const result=brokerIds.length?await db.from("brokers").select("id").in("id",brokerIds).eq("status","active").eq("is_sample",false):{data:[],error:null};
 if(result.error)throw new Error("AI draft broker eligibility unavailable");
 const picked=selectNewsDrafts(input,new Set<string>((result.data??[]).map(b=>b.id)),now,flags);
 const day=now.toISOString().slice(0,10);
 const tasks:{slug:string;title:string;kind:"broker"|"trading";items:DraftInput[]}[]=[];
 if(picked.market.length)tasks.push({slug:"ai-market-analysis-"+day,title:"Daily market analysis — "+day,kind:"trading",items:picked.market});
 for(const item of picked.broker)tasks.push({slug:"ai-broker-article-"+item.article.id,title:truncate("Broker update: "+item.article.title,300),kind:"broker",items:[item]});
 if(!tasks.length)return {news_drafts:0,news_draft_skip:"insufficient eligible current sources"};
 let count=0,skipped=0;
 for(const task of tasks){
  const {data:existing,error:lookupError}=await db.from("news_articles").select("id").eq("slug",task.slug).maybeSingle();
  if(lookupError)throw new Error("AI draft duplicate check unavailable");
  if(existing){skipped++;continue;}
  const ai=await getAiSettings();
  if(!ai?.enabled||!isProviderConfigured(ai.active_provider))throw new Error("Authorized AI provider not configured");
  const sourceBody=task.items.map((x,i)=>"Source "+(i+1)+": "+x.source.name+"\n"+x.article.original_published_at+"\n"+truncate(x.article.title,300)+"\n"+truncate(x.article.summary??"",300)+"\n"+x.article.original_url).join("\n\n");
  const system=buildSystemPrompt(ai.system_instructions,[]);
  const user=buildUserPrompt({content_type:"website_article",language:"en",tone:"Neutral",include_cta:false,include_hashtags:false,custom_instructions:"Use only the supplied facts; distinguish observed releases from interpretation and uncertainty. No forecasts, trade instructions or new links. Mark unclear information for editorial verification."},{kind:"text",title:task.title,body:sourceBody});
  const started=Date.now();
  let body:string;
  try{
   const generated=await callProvider(ai.active_provider,{system,user,model:ai.model,temperature:Number(ai.temperature),maxTokens:Math.min(ai.max_output_tokens,1800),timeoutMs:ai.timeout_ms});
   const checked=safeDraftBody(generated.text);
   if(!checked)throw new Error("AI draft output requires correction");
   body=checked;
   const {error}=await db.from("ai_usage_logs").insert({feature:"automation",provider:ai.active_provider,model:ai.model,status:"success",input_tokens:generated.inputTokens??null,output_tokens:generated.outputTokens??null,latency_ms:Date.now()-started});
   if(error)throw new Error("AI draft usage logging failed");
  }catch{
   await db.from("ai_usage_logs").insert({feature:"automation",provider:ai.active_provider,model:ai.model,status:"failed",error_code:"news_draft_generation_failed",latency_ms:Date.now()-started});
   throw new Error("AI news draft generation failed or quota unavailable");
  }
  const first=task.items[0];
  const sourceLinks=task.items.map((x,i)=>"- Source "+(i+1)+": "+x.article.original_url).join("\n");
  const {error:insertError}=await db.from("news_articles").insert({slug:task.slug,title:task.title,news_type:task.kind,broker_id:task.kind==="broker"?first.article.broker_id:null,market:null,source_id:task.kind==="broker"?first.source.id:null,source_name:task.kind==="broker"?first.source.name:"Multiple attributed sources",original_url:task.kind==="broker"?first.article.original_url:null,original_published_at:task.kind==="broker"?first.article.original_published_at:null,content_origin:"ai_assisted",content:body+"\n\n## Original sources\n"+sourceLinks,status:"pending_review",needs_review_reason:"AI draft — verify every claim, entity, timestamp and source before publication",priority:"normal",published_at:null,show_on_home:false,is_sample:false});
  if(insertError){if(insertError.code==="23505"){skipped++;continue;}throw new Error("AI news draft persistence failed");}
  count++;
 }
 return {news_drafts:count,news_draft_duplicates:skipped};
}
