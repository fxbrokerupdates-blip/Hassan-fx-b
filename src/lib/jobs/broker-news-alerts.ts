import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {brokerAlertCandidate,type BrokerAlertSource,type BrokerAlertArticle} from "@/lib/news/broker-alert-policy";

const BATCH=20,PAGE=100,MAX_PAGES=5;
/** Uses the same article dedupe identity as the editorial notification action.
 * Only opted-in members following the exact active broker are selected by the existing RPC.
 * No external notification provider or quote source is called.
 */
export async function dispatchBrokerNewsAlerts(db:SupabaseClient,now=new Date()){
 const {data:sourceRows,error:sourceError}=await db.from("news_sources").select("id,name,feed_url,source_type,broker_id,enabled,trusted,collection_permitted,auto_publish,news_type").eq("news_type","broker").in("source_type",["broker_rss","broker_press"]).eq("enabled",true).eq("trusted",true).eq("collection_permitted",true).eq("auto_publish",true).not("broker_id","is",null).order("id").limit(200);
 if(sourceError)throw new Error("Broker alert source lookup failed");
 const sources=new Map<string,BrokerAlertSource>((sourceRows??[]).map(s=>[s.id,s as BrokerAlertSource]));
 if(!sources.size)return {broker_news_notices:0,broker_news_recipients:0,broker_news_scanned:0};
 const brokerIds=[...new Set([...sources.values()].flatMap(s=>s.broker_id?[s.broker_id]:[]))];
 const {data:brokers,error:brokerError}=await db.from("brokers").select("id").in("id",brokerIds).eq("status","active").eq("is_sample",false);
 if(brokerError)throw new Error("Broker alert eligibility lookup failed");
 const active=new Set<string>((brokers??[]).map(b=>b.id));
 let delivered=0,recipients=0,scanned=0;
 const cutoff=new Date(now.getTime()-86400000).toISOString();
 for(let page=0;page<MAX_PAGES&&delivered<BATCH;page++){
  const {data:rows,error:readError}=await db.from("news_articles").select("id,slug,title,summary,broker_id,source_id,status,news_type,is_sample,content_origin,needs_review_reason,published_at,original_published_at,original_url").in("source_id",[...sources.keys()]).eq("news_type","broker").eq("status","published").eq("is_sample",false).eq("content_origin","source_excerpt").is("needs_review_reason",null).gte("published_at",cutoff).lte("published_at",now.toISOString()).order("published_at",{ascending:true}).order("id").range(page*PAGE,page*PAGE+PAGE-1);
  if(readError)throw new Error("Broker alert article lookup failed");
  scanned+=rows?.length??0;
  for(const raw of rows??[]){
   if(delivered>=BATCH)break;
   const article=raw as BrokerAlertArticle,source=article.source_id?sources.get(article.source_id):undefined;
   const candidate=source?brokerAlertCandidate(article,source,active,now):null;
   if(!candidate)continue;
   const {error:enqueueError}=await db.from("notifications").upsert(candidate,{onConflict:"dedupe_key",ignoreDuplicates:true});
   if(enqueueError)throw new Error("Broker alert enqueue failed");
   const {data:existing,error:lookupError}=await db.from("notifications").select("id,status,category,audience,link,scheduled_at").eq("dedupe_key",candidate.dedupe_key).single();
   if(lookupError||!existing)throw new Error("Broker alert dedupe lookup failed");
   // Never re-send, override a cancellation or accelerate an editorial schedule.
   if(existing.status!=="draft"||existing.scheduled_at!==null)continue;
   // Do not auto-send an editorial draft addressed to a different audience.
   if(existing.category!==candidate.category||existing.link!==candidate.link||existing.audience?.type!=="broker_followers"||existing.audience?.broker_id!==article.broker_id)continue;
   const {data:count,error:deliveryError}=await db.rpc("deliver_notification",{p_notification:existing.id});
   if(deliveryError)throw new Error("Broker alert delivery failed");
   delivered++;recipients+=Number(count??0);
  }
  if((rows?.length??0)<PAGE)break;
 }
 return {broker_news_notices:delivered,broker_news_recipients:recipients,broker_news_scanned:scanned};
}
