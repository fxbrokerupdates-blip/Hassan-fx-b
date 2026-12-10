import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {safeFetch} from "@/lib/news/ssrf";
import {parseShowMyTradesCalendar,SMT_CALENDAR_URL,SMT_MIN_REFRESH_MS} from "@/lib/data/showmytrades-calendar";
// Server-side fetch only; never expose the raw provider feed.
export async function fetchShowMyTradesCalendar(etag?:string){
 const response=await safeFetch(SMT_CALENDAR_URL,{timeoutMs:10000,maxBytes:2_000_000,headers:{Accept:"application/json",...(etag?{"If-None-Match":etag}:{})}});
 if(response.status===304)return {status:"unchanged" as const,etag};
 if(response.status!==200)throw Error("Secondary calendar HTTP failure "+response.status);
 return {status:"received" as const,etag:response.headers.get("etag")??undefined,...parseShowMyTradesCalendar(response.body,new Date())};
}

export async function refreshSecondaryCalendar(db:SupabaseClient){
 const {data:job,error:jobError}=await db.from("scheduled_jobs").select("enabled").eq("key","economic_secondary_refresh").maybeSingle();
 if(jobError||job?.enabled!==true)throw Error("Secondary collection not activated");
 const {data:cached,error}=await db.from("economic_secondary_cache").select("etag,checked_at").eq("source","ShowMyTrades").maybeSingle();
 if(error)throw Error("Secondary cache unavailable");
 const now=Date.now();
 if(cached?.checked_at&&now-Date.parse(cached.checked_at)<SMT_MIN_REFRESH_MS)return {source:"ShowMyTrades",status:"within-cache-window"};
 const result=await fetchShowMyTradesCalendar(cached?.etag??undefined);
 if(result.status==="unchanged"){
  const {error:updateError}=await db.from("economic_secondary_cache").update({checked_at:new Date().toISOString()}).eq("source","ShowMyTrades");
  if(updateError)throw Error("Secondary cache check failed");
  return {source:"ShowMyTrades",status:"unchanged"};
 }
 const {data:stored,error:storeError}=await db.rpc("store_economic_secondary_cache",{p_generated:result.generatedAt,p_received:result.receivedAt,p_etag:result.etag??null,p_rows:result.rows});
 if(storeError)throw Error("Secondary cache write failed");
 return {source:"ShowMyTrades",status:stored?"stored":"older-snapshot-rejected",received:result.rows.length};
}
