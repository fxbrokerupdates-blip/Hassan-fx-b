import "server-only";
import {safeFetch} from "@/lib/news/ssrf";
import {seriesUrl,parseBlsSeries,type BlsSeries} from "@/lib/data/bls-public-series";
// Candidate only: shared persistent quota enforcement required before scheduling.
export async function fetchBlsPublicSeries(key:BlsSeries){
 const response=await safeFetch(seriesUrl(key),{timeoutMs:15000,maxBytes:2_000_000,headers:{Accept:"application/json"}});
 if(response.status!==200)throw Error("BLS public API HTTP "+response.status);
 return parseBlsSeries(response.body,key,new Date());
}
