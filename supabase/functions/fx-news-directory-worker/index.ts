// Private fixed-directory worker. No publisher URL fetches, no automatic rights grants.
const MAX=2000000, UA="FXBrokerUpdatesBot/2.0 (+https://www.forexbrokerupdates.com/about/)";
const categories:Record<string,string>={Q66344:"central_bank",Q11691:"exchange",Q319845:"institution",Q1123526:"institution",Q3591545:"institution",Q11032:"publisher",Q192283:"publisher"};
const reply=(s:number,x:unknown)=>new Response(JSON.stringify(x),{status:s,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function bounded(r:Response,limit:number){
 if(Number(r.headers.get("content-length")||0)>limit)throw Error("size");
 const reader=r.body?.getReader();if(!reader)return "";let n=0;const chunks:Uint8Array[]=[];
 try{while(true){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>limit)throw Error("size");chunks.push(x.value);}}finally{await reader.cancel().catch(()=>{});}
 const bytes=new Uint8Array(n);let off=0;for(const c of chunks){bytes.set(c,off);off+=c.length;}return new TextDecoder("utf-8",{fatal:true}).decode(bytes);
}
async function rpc(name:string,body:unknown){
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)throw Error("config");
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(8000),headers:{"Content-Type":"application/json","apikey":key,"Authorization":"Bearer "+key},body:JSON.stringify(body)});
 if(!r.ok){await r.body?.cancel().catch(()=>{});throw Error("rpc");}return JSON.parse(await bounded(r,MAX));
}
function seconds(h:string|null){if(!h)return 0;const n=/^\d+$/.test(h)?Number(h):Math.ceil((Date.parse(h)-Date.now())/1000);return Number.isFinite(n)?Math.min(2147483647,Math.max(0,n)):0;}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return reply(405,{status:"method"});
 let token:string;try{token=JSON.parse(await bounded(new Response(req.body,{headers:req.headers}),1024)).token;if(!/^[0-9a-f]{64}$/.test(token))throw Error("auth");}catch{return reply(403,{status:"unauthorized"});}
 let job:any;try{job=await rpc("news_engine_directory_claim",{p_token:token});}catch{return reply(403,{status:"unauthorized_or_unavailable"});}
 if(!job)return reply(200,{status:"no_due_batch"});
 let http:number|null=null,rows:any[]=[],retry=0;
 try{
 const m=/^wikidata-20261212-(Q\d+)-(\d+)$/.exec(job.batch_key),u=new URL(job.query_url);
 if(!m||!Object.hasOwn(categories,m[1])||u.origin!=="https://query.wikidata.org"||u.pathname!=="/sparql"||u.username||u.password||u.hash||u.searchParams.get("format")!=="json"||[...u.searchParams.keys()].some(k=>!["format","query"].includes(k))||!u.searchParams.get("query")?.includes("wd:"+m[1]+";"))throw Error("allowlist");
 const r=await fetch(u,{method:"GET",redirect:"manual",signal:AbortSignal.timeout(10000),headers:{"User-Agent":UA,"Accept":"application/sparql-results+json"}});
 http=r.status;retry=seconds(r.headers.get("retry-after"));
 if(http===200){
 if(!r.headers.get("content-type")?.includes("json"))throw Error("type");
 const list=JSON.parse(await bounded(r,MAX))?.results?.bindings;if(!Array.isArray(list)||list.length>250)throw Error("envelope");
 rows=list.map((x:any)=>({external_id:String(x.item?.value||"").match(/Q\d+$/)?.[0],organization:x.label?.value,website_url:x.site?.value,category:categories[m[1]],country:x.country?.value??null}));
 if(rows.some(x=>!x.external_id||typeof x.organization!=="string"||typeof x.website_url!=="string"))throw Error("record");
 }else await r.body?.cancel().catch(()=>{});
 }catch{http=null;rows=[];}
 try{const result=await rpc("news_engine_directory_finish",{p_key:job.batch_key,p_lease:job.lease,p_http:http,p_rows:rows,p_retry_after:retry});return reply(200,result);}catch{return reply(503,{status:"finish_failed"});}
});
