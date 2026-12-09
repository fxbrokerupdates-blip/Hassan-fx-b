import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {safeFetch} from "@/lib/news/ssrf";
import {BLS_SERIES,seriesUrl,parseBlsSeries,type BlsSeries} from "@/lib/data/bls-public-series";
// Internal transport; scheduled collection reserves a persistent quota first.
export async function fetchBlsPublicSeries(key:BlsSeries){
 const response=await safeFetch(seriesUrl(key),{timeoutMs:15000,maxBytes:2_000_000,headers:{Accept:"application/json"}});
 if(response.status!==200)throw Error("BLS public API HTTP "+response.status);
 return parseBlsSeries(response.body,key,new Date());
}

export async function refreshBlsSeries(db:SupabaseClient){
 const {data:job,error:jobError}=await db.from("scheduled_jobs").select("enabled").eq("key","bls_series_refresh").maybeSingle();
 if(jobError||job?.enabled!==true)throw Error("Historical BLS collection not activated");
 let inserted=0,received=0,attempted=0;
 const failed:string[]=[];
 for(const key of Object.keys(BLS_SERIES) as BlsSeries[]){
  const {data:allowed,error:quotaError}=await db.rpc("reserve_bls_series_request");
  if(quotaError)throw Error("Cannot reserve BLS request budget");
  if(allowed!==true)break;
  attempted++;
  try{
   const result=await fetchBlsPublicSeries(key);
   const {data,error}=await db.rpc("import_bls_series_snapshot",{p_series:key,p_received:result.receivedAt,p_url:result.source,p_rows:result.rows});
   if(error)throw Error("Historical storage failed");
   received+=result.rows.length;inserted+=Number(data??0);
  }catch{failed.push(key);}
 }
 if(failed.length)throw Error("BLS series failed: "+failed.join(", ")+"; preserved inserted="+inserted);
 return {attempted,received,inserted,vintage:"latest-revisable",quotaLimited:attempted<5};
}
