// Dedicated owner-host credential; never passes service role to the Python worker.
const out=(status:number,x:unknown)=>new Response(JSON.stringify(x),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async(req)=>{
 if(req.method!=="POST")return out(405,{status:"method"});
 const token=(req.headers.get("authorization")||"").match(/^Bearer ([a-f0-9]{64})$/)?.[1];if(!token)return out(403,{status:"unauthorized"});
 try{
 const reader=req.body?.getReader();if(!reader)return out(400,{status:"body"});let n=0,b="";const dec=new TextDecoder();
 try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>1000000)return out(413,{status:"size"});b+=dec.decode(x.value,{stream:true});}}finally{await reader.cancel().catch(()=>{});}
 const j=JSON.parse(b);
 if(!(j.op==="claim"&&j.results===null)&&!(j.op==="finish"&&Array.isArray(j.results)&&j.results.length>=1&&j.results.length<=20))return out(400,{status:"operation"});
 const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),base=Deno.env.get("SUPABASE_URL");if(!key||!base)return out(503,{status:"configuration"});
 const r=await fetch(base+"/rest/v1/rpc/news_probe_host_rpc",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({p_token:token,p_op:j.op,p_results:j.results})});
 if(!r.ok){await r.body?.cancel();return out(r.status===401||r.status===403?403:409,{status:"queue_rejected"});}
 return out(200,await r.json());
 }catch{return out(503,{status:"request_failed"});}
});