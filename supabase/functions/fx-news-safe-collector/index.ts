// Candidate: authenticated, fixed publisher allowlist, no redirect following or arbitrary URLs.
const allowed=new Set([
 "https://www.cftc.gov/RSS/RSSGP/rssgp.xml",
 "https://www.sec.gov/news/pressreleases.rss",
 "https://www.census.gov/economic-indicators/indicator.xml",
 "https://www.federalreserve.gov/feeds/press_monetary.xml",
 "https://www.rba.gov.au/rss/rss-cb-media-releases.xml",
 "https://www.bankofcanada.ca/content_type/press-releases/feed/",
 ...["hm-treasury","hm-revenue-customs","department-for-business-and-trade","competition-and-markets-authority","uk-export-finance"].map(s=>"https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D="+s)
]);
const UA="FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)";
const maxBytes=2000000;
const response=(status:number,obj:unknown)=>new Response(JSON.stringify(obj),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function readBounded(r:Response,limit:number){
 if(Number(r.headers.get("content-length")||0)>limit)throw Error("oversize");
 const reader=r.body?.getReader();if(!reader)return "";
 const chunks:Uint8Array[]=[];let total=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.length;if(total>limit)throw Error("oversize");chunks.push(value);}}
 finally{await reader.cancel().catch(()=>{});}
 const buf=new Uint8Array(total);let pos=0;for(const chunk of chunks){buf.set(chunk,pos);pos+=chunk.length;}
 return new TextDecoder("utf-8",{fatal:true}).decode(buf);
}
function robotsAllowed(text:string,url:string){
 const groups:{agents:string[];rules:[string,string][]}[]=[];let agents:string[]=[],rules:[string,string][]=[],directives=false;
 for(const raw of text.split(/\r?\n/)){const line=raw.split("#",1)[0].trim(),idx=line.indexOf(":");if(idx<0)continue;const k=line.slice(0,idx).trim().toLowerCase(),v=line.slice(idx+1).trim();
 if(k==="user-agent"){if(directives){groups.push({agents,rules});agents=[];rules=[];directives=false;}agents.push(v.toLowerCase());}
 else if(agents.length&&["allow","disallow","crawl-delay","request-rate"].includes(k)){rules.push([k,v]);directives=true;}}
 if(agents.length)groups.push({agents,rules});
 const scores=groups.map(g=>({score:Math.max(-1,...g.agents.filter(a=>a==="*"||a&&"fxbrokerupdatesbot".includes(a)).map(a=>a==="*"?0:a.length)),rules:g.rules}));
 const best=Math.max(-1,...scores.map(g=>g.score));if(best<0)return true;
 const selected=scores.filter(g=>g.score===best).flatMap(g=>g.rules);
 if(selected.some(([k,v])=>["crawl-delay","request-rate"].includes(k)&&v))return false;
 const u=new URL(url);const norm=(s:string)=>s.replace(/%([0-9a-f]{2})/gi,(m,h)=>{const c=String.fromCharCode(parseInt(h,16));return /[A-Za-z0-9._~-]/.test(c)?c:m.toUpperCase();});
 const path=norm(u.pathname+u.search);let longest=-1,allow=true;
 for(const [k,v] of selected){if(!v||!["allow","disallow"].includes(k))continue;const rule=norm(v),end=rule.endsWith("$"),base=end?rule.slice(0,-1):rule;const esc=(s:string)=>s.replace(/[.*+?^$(){}|[\]\\]/g,"\\$&");const pattern="^"+base.split("*").map(esc).join(".*")+(end?"$":"");const len=base.replace(/\*/g,"").length;if(new RegExp(pattern).test(path)&&(len>longest||len===longest&&k==="allow")){longest=len;allow=k==="allow";}}
 return allow;
}
async function get(url:string,limit:number){
 const r=await fetch(url,{method:"GET",redirect:"error",signal:AbortSignal.timeout(7000),headers:{"User-Agent":UA,"Accept":"application/rss+xml, application/atom+xml, application/xml, text/plain"}});
 if(r.status===200&&limit===maxBytes&&!/xml|rss|atom/i.test(r.headers.get("content-type")||"")){await r.body?.cancel();throw Error("invalid_feed_content_type");}
 const text=r.status===200?await readBounded(r,limit):"";if(r.status!==200)await r.body?.cancel().catch(()=>{});
 return {status:r.status,text};
}
async function rpc(name:string,body:unknown){
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!base||!key)throw Error("Server configuration unavailable");
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(8000),headers:{"Content-Type":"application/json","apikey":key,"Authorization":"Bearer "+key},body:JSON.stringify(body)});
 if(!r.ok){await r.body?.cancel().catch(()=>{});throw Error("database_rpc_"+r.status);}
 return await r.json();
}
type Claim={source_id:string;endpoint:string;lease:string;policy_allowed?:boolean};
async function govEnrich(c:Claim,atom:string,robots:string){
 const candidates=await rpc("news_engine_gov_candidates",{p_source:c.source_id,p_lease:c.lease,p_xml:atom});
 if(!Array.isArray(candidates)||candidates.length>3)throw Error("invalid_candidates");
 const org=new URL(c.endpoint).searchParams.get("organisations[]");
 const items:string[]=[];let restricted=0,unavailable=0,identity=0,dateRejected=0;
 const escape=(x:string)=>x.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
 for(const link of candidates){
  if(typeof link!=="string"||!/^https:\/\/www\.gov\.uk\/government\/(news|speeches)\/[a-z0-9-]+$/.test(link))continue;
  const path=new URL(link).pathname,url="https://www.gov.uk/api/content"+path;
  if(!robotsAllowed(robots,url)){restricted++;continue;}
  try{
   const res=await fetch(url,{method:"GET",redirect:"error",signal:AbortSignal.timeout(3000),headers:{"User-Agent":UA,"Accept":"application/json"}});
   if(res.status!==200){unavailable++;await res.body?.cancel().catch(()=>{});continue;}
   const doc=JSON.parse(await readBounded(res,maxBytes));
   const orgs=[...(Array.isArray(doc.links?.organisations)?doc.links.organisations:[]),...(Array.isArray(doc.links?.primary_publishing_organisation)?doc.links.primary_publishing_organisation:[])];
   if(doc.base_path!==path||doc.locale!=="en"||doc.withdrawn_notice||!orgs.some(x=>x?.base_path==="/government/organisations/"+org)){identity++;continue;}
   if(typeof doc.title!=="string"||typeof doc.first_published_at!=="string"||!/T.*(?:Z|[+-]\d{2}:\d{2})$/.test(doc.first_published_at))continue;
   const d=Date.parse(doc.first_published_at);
   if(!Number.isFinite(d)||d<Date.now()-30*86400000||d>Date.now()+300000){dateRejected++;continue;}
   items.push("<item><title>"+escape(doc.title)+"</title><link>"+escape(link)+"</link><pubDate>"+escape(doc.first_published_at)+"</pubDate></item>");
  }catch{continue;}
 }
 return {xml:"<rss><channel>"+items.join("")+"</channel></rss>",status:items.length?"ok":restricted?"robots_restricted":candidates.length===0?"no_eligible_atom_links":identity?"publisher_identity_unconfirmed":dateRejected?"no_current_original_dates":unavailable?"content_api_unavailable":"no_verified_content_items"};
}
async function collect(c:Claim){
 let status="transport_failed",http:number|null=null,xml:string|null=null;
 try{
 if(!allowed.has(c.endpoint)&&!(c.policy_allowed===true&&/^https:\/\/(?:www\.)?[a-z0-9.-]+\/(?:[^\s<>@\\]*)$/i.test(c.endpoint)&&!new URL(c.endpoint).port&&!new URL(c.endpoint).username&&!new URL(c.endpoint).password))status="not_allowlisted";
 else{
 const robots=await get(new URL(c.endpoint).origin+"/robots.txt",256000);
 if(robots.status!==404&&(robots.status!==200||!robotsAllowed(robots.text,c.endpoint)))status="robots_restricted";
 else{const feed=await get(c.endpoint,maxBytes);http=feed.status;status=http===200?"ok":"http_failed";xml=http===200?feed.text:null;if(xml&&new URL(c.endpoint).hostname==="www.gov.uk"){const enriched=await govEnrich(c,xml,robots.text);xml=enriched.xml;status=enriched.status;}}
 }}catch{status="transport_failed";}
 try{return await rpc("news_engine_edge_finish",{p_source:c.source_id,p_lease:c.lease,p_status:status,p_http:http,p_xml:xml});}
 catch{return {status:"database_finish_failed"};}
}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return response(405,{error:"method"});
 let token:string;
 try{const body=JSON.parse(await readBounded(new Response(req.body,{headers:req.headers}),1024));token=body.token;if(typeof token!=="string"||!/^[0-9a-f]{64}$/.test(token))return response(403,{error:"unauthorized"});}
 catch{return response(403,{error:"unauthorized"});}
 let claimed:Claim[];
 try{claimed=await rpc("news_engine_edge_claim",{p_token:token});}
 catch{return response(403,{error:"unauthorized_or_unavailable"});}
 if(!Array.isArray(claimed)||claimed.length>3)return response(500,{error:"claim_invalid"});
 const results=await Promise.all(claimed.map(collect));
 return response(results.some(r=>r.status==="database_finish_failed")?503:200,{claimed:claimed.length,results});
});