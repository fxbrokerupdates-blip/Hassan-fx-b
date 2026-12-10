import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";
import {safeFetch} from "@/lib/news/ssrf";
import {BOC_RATE_URL,EUROSTAT_HICP_URL,parseBocRate,parseEurostatHicp} from "@/lib/data/international-economic-series";
import {ONS_CPI_URL,parseOnsCpi} from "@/lib/data/ons-economic-series";
import {RBA_TARGET_URL,parseRbaTarget} from "@/lib/data/rba-economic-series";
import {SNB_RATE_URL,parseSnbRate} from "@/lib/data/snb-economic-series";
export async function refreshInternationalSeries(db:SupabaseClient){
 const {data:job,error:jobError}=await db.from("scheduled_jobs").select("enabled").eq("key","international_series_refresh").maybeSingle();
 if(jobError||job?.enabled!==true)throw Error("International series collection not activated");
 let received=0,inserted=0;const failures:string[]=[];
 for(const [url,parse] of [[BOC_RATE_URL,parseBocRate],[EUROSTAT_HICP_URL,parseEurostatHicp],[ONS_CPI_URL,parseOnsCpi],[RBA_TARGET_URL,parseRbaTarget],[SNB_RATE_URL,parseSnbRate]] as const){
  try{
   const response=await safeFetch(url,{timeoutMs:15000,maxBytes:url===SNB_RATE_URL?5_000_000:2_000_000,headers:{Accept:url===RBA_TARGET_URL||url===SNB_RATE_URL?"text/csv":"application/json"}});
   if(response.status!==200)throw Error("HTTP failure");
   const result=parse(response.body,new Date());
   const {data,error}=await db.rpc("import_international_series",{p_series:result.series,p_received:result.receivedAt,p_rows:result.rows});
   if(error)throw Error("Storage failure");
   received+=result.rows.length;inserted+=Number(data??0);
  }catch{failures.push(url===BOC_RATE_URL?"Bank of Canada":url===ONS_CPI_URL?"ONS":url===RBA_TARGET_URL?"RBA":url===SNB_RATE_URL?"SNB":"Eurostat");}
 }
 if(failures.length)throw Error("International sources failed: "+failures.join(", ")+"; preserved inserts="+inserted);
 return {received,inserted,vintage:"latest-revisable"};
}
