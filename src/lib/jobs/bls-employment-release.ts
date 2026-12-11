import "server-only";
import {safeFetch} from "@/lib/news/ssrf";
import {BLS_EMPLOYMENT_SUMMARY,parseEmploymentRelease} from "@/lib/data/bls-employment-release";
/** Candidate official result collector. Requires an independently confirmed
 * scheduled release timestamp; never polls before the embargo has passed. */
export async function fetchEmploymentRelease(releaseDate:string,reference:string,scheduledUtc:string){
 const t=Date.parse(scheduledUtc);
 if(!Number.isFinite(t)||Date.now()<t)throw Error("Release not yet due");
 const response=await safeFetch(BLS_EMPLOYMENT_SUMMARY,{timeoutMs:15000,maxBytes:2_000_000,headers:{Accept:"text/html"}});
 if(response.status!==200)throw Error("BLS release HTTP failure "+response.status);
 return parseEmploymentRelease(response.body,releaseDate,reference);
}
