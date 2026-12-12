// Bounded development acceptance only. Exact reviewed commit identities; no general branch trust.
const ISS="https://token.actions.githubusercontent.com",AUD="fx-news-probe-development-acceptance",REF="refs/heads/global-ai-news-engine-v1";
const approved=new Set(["0f64efa4bbd6539fa93a6fca9a341fddf4a23611","d9149cb0f5220cb3cbcb39e7d9325029344803a3"]);
const REPO="fxbrokerupdates-blip/Hassan-fx-b",dec=new TextDecoder();
const bytes=(s:string)=>Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")),x=>x.charCodeAt(0));
let jwks:any[]=[];let expiry=0;
async function authorized(req:Request){
 const bearer=req.headers.get("authorization")||"";if(!bearer.startsWith("Bearer ")||bearer.length>16000)return false;
 const a=bearer.slice(7).split(".");if(a.length!==3||a.some(x=>!/^[A-Za-z0-9_-]+$/.test(x)))return false;
 const h=JSON.parse(dec.decode(bytes(a[0]))),c=JSON.parse(dec.decode(bytes(a[1]))),now=Date.now()/1000;
 if(h.alg!=="RS256"||typeof h.kid!=="string"||c.iss!==ISS||c.aud!==AUD||String(c.repository_id)!=="1469830815"||String(c.repository_owner_id)!=="360582038"||c.repository!==REPO||c.ref!==REF||!approved.has(c.sha)||c.workflow_sha!==c.sha||c.workflow_ref!==REPO+"/.github/workflows/news-candidate-runner.yml@"+REF||c.event_name!=="push"||typeof c.exp!=="number"||typeof c.iat!=="number"||typeof c.nbf!=="number"||c.exp<=now||c.iat>now+30||c.nbf>now+30||c.exp-c.iat>600||now-c.iat>600)return false;
 if(expiry<Date.now()||!jwks.some(k=>k.kid===h.kid)){const r=await fetch(ISS+"/.well-known/jwks",{redirect:"error",signal:AbortSignal.timeout(5000)});if(!r.ok)return false;const j=await r.json();if(!Array.isArray(j.keys)||j.keys.length>30)return false;jwks=j.keys;expiry=Date.now()+300000;}
 const k=jwks.find(k=>k.kid===h.kid&&k.kty==="RSA"&&(!k.alg||k.alg==="RS256"));if(!k)return false;
 const pk=await crypto.subtle.importKey("jwk",k,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
 return crypto.subtle.verify("RSASSA-PKCS1-v1_5",pk,bytes(a[2]),new TextEncoder().encode(a[0]+"."+a[1]));
}
function out(status:number,data:unknown){return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}})}
Deno.serve(async req=>{
 if(req.method!=="POST")return out(405,{status:"method"});
 try{if(!await authorized(req))return out(403,{status:"unauthorized"});}catch{return out(403,{status:"unauthorized"});}
 try{
 const reader=req.body?.getReader();if(!reader)return out(400,{status:"body"});
 let n=0,b="";try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>1000000)return out(413,{status:"size"});b+=dec.decode(x.value,{stream:true});}}finally{await reader.cancel().catch(()=>{});}
 const j=JSON.parse(b);let fn:string,payload:unknown;
 if(j.op==="claim"&&j.results===null){fn="news_probe_runner_claim";payload={};}
 else if(j.op==="finish"&&Array.isArray(j.results)&&j.results.length>=1&&j.results.length<=20){fn="news_probe_runner_finish";payload={p_results:j.results};}
 else return out(400,{status:"operation"});
 const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),base=Deno.env.get("SUPABASE_URL");if(!key||!base)return out(503,{status:"configuration"});
 const r=await fetch(base+"/rest/v1/rpc/"+fn,{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});
 if(!r.ok){await r.body?.cancel();return out(409,{status:"queue_rejected"});}
 return out(200,await r.json());
 }catch{return out(503,{status:"request_failed"});}
});