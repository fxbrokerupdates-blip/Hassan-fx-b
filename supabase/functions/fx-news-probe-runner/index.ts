// Bounded development acceptance only. Exact reviewed commit identities; no general branch trust.
const ISS="https://token.actions.githubusercontent.com",AUD="fx-news-probe-development-acceptance",REF="refs/heads/global-ai-news-engine-v1";
const approved=new Set(["0f64efa4bbd6539fa93a6fca9a341fddf4a23611","d9149cb0f5220cb3cbcb39e7d9325029344803a3"]);
const REPO="fxbrokerupdates-blip/Hassan-fx-b",dec=new TextDecoder();
const PIN="b37cad1e908d2149eb756a64c612d63ed007ffe1",TEST="4198cc44757d6a96b92b861f535f4b72435e33b0",CALLER=REPO+"/.github/workflows/news-probe-scheduled.yml@";
const bytes=(s:string)=>Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")),x=>x.charCodeAt(0));
let jwks:any[]=[];let expiry=0;
async function authorized(req:Request){
 const bearer=req.headers.get("authorization")||"";if(!bearer.startsWith("Bearer ")||bearer.length>16000)return false;
 const a=bearer.slice(7).split(".");if(a.length!==3||a.some(x=>!/^[A-Za-z0-9_-]+$/.test(x)))return false;
 const h=JSON.parse(dec.decode(bytes(a[0]))),c=JSON.parse(dec.decode(bytes(a[1]))),now=Date.now()/1000;
 const common=h.alg==="RS256"&&typeof h.kid==="string"&&c.iss===ISS&&c.aud===AUD&&String(c.repository_id)==="1469830815"&&String(c.repository_owner_id)==="360582038"&&c.repository===REPO&&typeof c.exp==="number"&&typeof c.iat==="number"&&typeof c.nbf==="number"&&c.exp>now&&c.iat<=now+30&&c.nbf<=now+30&&c.exp-c.iat<=600&&now-c.iat<=600;
 if(!common)return false;
 const scheduled=c.job_workflow_sha===PIN&&c.job_workflow_ref===REPO+"/.github/workflows/news-probe-reusable.yml@"+PIN&&c.workflow_sha===c.sha&&((c.ref==="refs/heads/main"&&c.workflow_ref===CALLER+"refs/heads/main"&&["schedule","workflow_dispatch"].includes(c.event_name))||(c.ref===REF&&c.workflow_ref===CALLER+REF&&c.event_name==="push"&&c.sha===TEST));
 const acceptance=c.ref===REF&&approved.has(c.sha)&&c.workflow_sha===c.sha&&c.workflow_ref===REPO+"/.github/workflows/news-candidate-runner.yml@"+REF&&c.event_name==="push";
 if(!scheduled&&!acceptance)return false;
 if(expiry<Date.now()||!jwks.some(k=>k.kid===h.kid)){const r=await fetch(ISS+"/.well-known/jwks",{redirect:"error",signal:AbortSignal.timeout(5000)});if(!r.ok)return false;const j=await r.json();if(!Array.isArray(j.keys)||j.keys.length>30)return false;jwks=j.keys;expiry=Date.now()+300000;}
 const k=jwks.find(k=>k.kid===h.kid&&k.kty==="RSA"&&(!k.alg||k.alg==="RS256"));if(!k)return false;
 const pk=await crypto.subtle.importKey("jwk",k,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
 return await crypto.subtle.verify("RSASSA-PKCS1-v1_5",pk,bytes(a[2]),new TextEncoder().encode(a[0]+"."+a[1]))?(scheduled?"scheduled":"acceptance"):false;
}
function out(status:number,data:unknown){return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}})}
Deno.serve(async req=>{
 if(req.method!=="POST")return out(405,{status:"method"});
 let mode:string|false;try{mode=await authorized(req);if(!mode)return out(403,{status:"unauthorized"});}catch{return out(403,{status:"unauthorized"});}
 try{
 const reader=req.body?.getReader();if(!reader)return out(400,{status:"body"});
 let n=0,b="";try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>1000000)return out(413,{status:"size"});b+=dec.decode(x.value,{stream:true});}}finally{await reader.cancel().catch(()=>{});}
 const j=JSON.parse(b);let fn:string,payload:unknown;
 if(j.op==="claim"&&j.results===null){fn=mode==="scheduled"?"news_probe_scheduled_claim":"news_probe_runner_claim";payload={};}
 else if(j.op==="finish"&&Array.isArray(j.results)&&j.results.length>=1&&j.results.length<=20){fn="news_probe_runner_finish";payload={p_results:j.results};}
 else return out(400,{status:"operation"});
 const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),base=Deno.env.get("SUPABASE_URL");if(!key||!base)return out(503,{status:"configuration"});
 const r=await fetch(base+"/rest/v1/rpc/"+fn,{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});
 if(!r.ok){await r.body?.cancel();return out(409,{status:"queue_rejected"});}
 return out(200,await r.json());
 }catch{return out(503,{status:"request_failed"});}
});