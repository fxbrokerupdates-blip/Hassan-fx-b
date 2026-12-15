// Data: The GDELT Project (https://www.gdeltproject.org/).
// Private discovery only. No publisher content fetch, title storage, images or publication grants.
const queries=['("central bank" OR "interest rates" OR "monetary policy")','("forex" OR "currency market" OR "foreign exchange")','("gold prices" OR "crude oil" OR "commodity prices")','("inflation" OR "consumer price index" OR "economic growth")','("financial regulator" OR "securities regulation" OR "broker dealer")','("stock market" OR "bond yields" OR "financial markets")'];
const MAX=2000000;
const response=(status:number,obj:unknown)=>new Response(JSON.stringify(obj),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function read(r:Response,limit:number){const reader=r.body?.getReader();if(!reader)return new Uint8Array();let n=0;const chunks:Uint8Array[]=[];try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>limit)throw Error("size");chunks.push(x.value);}}finally{await reader.cancel().catch(()=>{});}const out=new Uint8Array(n);let i=0;for(const c of chunks){out.set(c,i);i+=c.length;}return out;}
async function rpc(name:string,payload:unknown){const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)throw Error("config");const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(7000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});if(!r.ok){await r.body?.cancel();throw Error("rpc");}return JSON.parse(new TextDecoder().decode(await read(r,MAX)));}
const hash=async(s:string)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)))).map(x=>x.toString(16).padStart(2,"0")).join("");
function seen(s:unknown){if(typeof s!=="string")return null;const m=/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(s);if(!m)return null;const t=m[1]+"-"+m[2]+"-"+m[3]+"T"+m[4]+":"+m[5]+":"+m[6]+"Z";return Number.isFinite(Date.parse(t))?t:null;}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return response(405,{status:"method"});
 let token:string;try{token=JSON.parse(new TextDecoder().decode(await read(new Response(req.body),1024))).token;if(typeof token!=="string"||!/^[a-f0-9]{64}$/.test(token))throw Error("auth");}catch{return response(403,{status:"unauthorized"});}
 let job:any;try{job=await rpc("news_aggregator_claim",{p_token:token});}catch{return response(403,{status:"unauthorized_or_unavailable"});}
 if(!job)return response(200,{status:"not_due"});
 let http:number|null=null,bytes=0,retry=0,rows:any[]=[];
 try{
 if(!Number.isInteger(job.cursor)||job.cursor<0||job.cursor>=queries.length)throw Error("cursor");
 const u=new URL("https://api.gdeltproject.org/api/v2/doc/doc");u.search=new URLSearchParams({query:queries[job.cursor],mode:"artlist",format:"json",maxrecords:"250",timespan:"24h",sort:"datedesc"}).toString();
 const r=await fetch(u,{redirect:"manual",signal:AbortSignal.timeout(14000),headers:{"User-Agent":"FXBrokerUpdatesBot/2.0 (+https://www.forexbrokerupdates.com/about/)","Accept":"application/json"}});
 http=r.status;const rh=r.headers.get("retry-after");if(rh){const d=/^\d+$/.test(rh)?Number(rh):Math.ceil((Date.parse(rh)-Date.now())/1000);if(Number.isFinite(d))retry=Math.min(2147483647,Math.max(0,d));}
 if(http===200){const raw=await read(r,MAX);bytes=raw.length;const data=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(raw));if(!Array.isArray(data.articles)||data.articles.length>250)throw Error("envelope");
 for(const a of data.articles){try{const url=new URL(a.url);if(!["https:","http:"].includes(url.protocol)||url.username||url.password||url.port||!url.hostname.includes(".")||!/[a-z]{2,}$/i.test(url.hostname))continue;url.hash="";for(const k of [...url.searchParams.keys()])if(/^utm_|^(fbclid|gclid)$/i.test(k))url.searchParams.delete(k);const stamp=seen(a.seendate);if(!stamp||url.href.length>2048)continue;const normalized=typeof a.title==="string"?a.title.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]+/gu," ").trim().slice(0,500):"";rows.push({url:url.href,domain:url.hostname.toLowerCase().replace(/^www\./,""),seen_at:stamp,language:typeof a.language==="string"?a.language:null,source_country:typeof a.sourcecountry==="string"?a.sourcecountry:null,title_fingerprint:normalized?await hash(normalized):null});}catch{continue;}}
 }else await r.body?.cancel();
 }catch{http=null;rows=[];}
 try{return response(200,await rpc("news_aggregator_finish",{p_lease:job.lease,p_http:http,p_rows:rows,p_bytes:bytes,p_retry:retry}));}catch{return response(503,{status:"finish_failed"});}
});
