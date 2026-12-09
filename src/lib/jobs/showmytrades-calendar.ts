import "server-only";
import {safeFetch} from "@/lib/news/ssrf";
import {parseShowMyTradesCalendar,SMT_CALENDAR_URL} from "@/lib/data/showmytrades-calendar";
// Candidate only: call from a server-side scheduled worker after acceptance.
// No browser fetching, public relay, persistence or paid activation.
export async function fetchShowMyTradesCalendar(etag?:string){
 const response=await safeFetch(SMT_CALENDAR_URL,{timeoutMs:10000,maxBytes:2_000_000,headers:{Accept:"application/json",...(etag?{"If-None-Match":etag}:{})}});
 if(response.status===304)return {status:"unchanged" as const,etag};
 if(response.status!==200)throw Error("Secondary calendar HTTP failure "+response.status);
 return {status:"received" as const,etag:response.headers.get("etag")??undefined,...parseShowMyTradesCalendar(response.body,new Date())};
}
