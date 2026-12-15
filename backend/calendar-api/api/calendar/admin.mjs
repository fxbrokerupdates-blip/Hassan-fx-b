// Existing Vercel calendar project: authorized execution of existing due collectors.
// No schedule mutation, arbitrary URL, privileged key, or cache bypass.
import collectCalendar from './public.mjs';
const allowedOrigins=new Set(['https://forexbrokerupdates.com','https://www.forexbrokerupdates.com']);
const validOrigin=(origin)=>!origin||allowedOrigins.has(origin)||(process.env.FX_LOCAL_ACCEPTANCE==='1'&&origin==='http://localhost:3100');
const allowedActions=new Set(['health','collect_due']);
async function authorize(req,permission){
 const url=process.env.SUPABASE_URL||process.env.NEXT_PUBLIC_SUPABASE_URL;
 const key=process.env.SUPABASE_ANON_KEY||process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
 const auth=req.headers.authorization;
 if(!url||!key)return {status:503,error:'Authorization service not configured'};
 if(typeof auth!=='string'||!/^Bearer [A-Za-z0-9_.-]{20,8192}$/.test(auth))return {status:401,error:'Authentication required'};
 const base=new URL(url);if(base.protocol!=='https:'&&!(process.env.FX_LOCAL_ACCEPTANCE==='1'&&base.hostname==='localhost'&&base.port==='54321'))return {status:503,error:'Invalid authorization service'};
 const headers={apikey:key,Authorization:auth,'Content-Type':'application/json'};
 try{
  const u=await fetch(new URL('/auth/v1/user',base),{headers,redirect:'error',signal:AbortSignal.timeout(5000)});
  if(!u.ok)return {status:401,error:'Authentication rejected'};
  const user=await u.json();if(!user.id)return {status:401,error:'Authentication rejected'};
  const results=await Promise.all([['is_staff',{}],['has_permission',{p_permission:permission}],['fx_active_session',{}]].map(([fn,body])=>fetch(new URL('/rest/v1/rpc/'+fn,base),{method:'POST',headers,body:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(5000)})));
  if(results.some(r=>!r.ok))return {status:403,error:'Permission rejected'};
  if((await Promise.all(results.map(r=>r.json()))).some(x=>x!==true))return {status:403,error:'Permission rejected'};
  return {status:200};
 }catch{return {status:503,error:'Authorization service unavailable'};}
}
export default async function handler(req,res){
 const origin=req.headers.origin;
 res.setHeader('Cache-Control','no-store');res.setHeader('Vary','Origin');res.setHeader('X-Content-Type-Options','nosniff');
 if(!validOrigin(origin))return res.status(403).json({error:'Origin not allowed'});
 if(origin)res.setHeader('Access-Control-Allow-Origin',origin);
 if(req.method==='OPTIONS'){res.setHeader('Access-Control-Allow-Methods','POST, OPTIONS');res.setHeader('Access-Control-Allow-Headers','Authorization, Content-Type');return res.status(204).end();}
 if(req.method!=='POST')return res.status(405).json({error:'Method not allowed'});
 let body=req.body;
 if(typeof body==='string'){try{body=JSON.parse(body)}catch{return res.status(400).json({error:'Invalid request'})}}
 if(!body||Array.isArray(body)||typeof body!=='object'||Object.keys(body).length!==1||!allowedActions.has(body.action))return res.status(400).json({error:'Only existing health or due collection operations are supported'});
 const auth=await authorize(req,body.action==='collect_due'?'jobs.manage':'health.view');
 if(auth.status!==200)return res.status(auth.status).json({error:auth.error});
 // Existing handler applies source allowlist, bounded downloads, validation, caching and backoff.
 let status=200;
 const proxy={setHeader(){},status(n){status=n;return this},end(){return res.status(status).end()},json(data){
  if(status!==200||!data||data.schema!==1||!data.sourceHealth)return res.status(503).json({error:'Collector unavailable'});
  const sources=Object.entries(data.sourceHealth).map(([name,v])=>({name,status:v.status,lastSuccess:v.lastSuccess,events:v.events}));
  const successful=sources.filter(x=>x.status==='success'&&x.lastSuccess&&x.events>0).length;
  return res.status(200).json({status:successful?'available':'unavailable',successfulSources:successful,generatedAt:data.generatedAt,events:data.events?.length??0,sources,action:body.action,execution:'existing due collection; cache and backoff preserved'});
 }};
 try{return await collectCalendar({method:'GET',headers:{}},proxy)}catch{return res.status(503).json({error:'Collector execution failed'})}
}
