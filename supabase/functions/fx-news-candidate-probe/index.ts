// Metadata-only public discovery. No articles or feed bodies are collected.
// Deno-native DNS-pinned direct IPv4 TLS; no redirect, proxy, fallback fetch, credentials or rights grants.
const UA="FXBrokerUpdatesBot/2.1 (+https://www.forexbrokerupdates.com/about/)";
const DEC=new TextDecoder(),MAX=1000000;
const reply=(status:number,x:unknown)=>new Response(JSON.stringify(x),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const norm=(s:string)=>s.toLowerCase().replace(/^www\./,"");
function publicIP(ip:string){
 const a=ip.split(".");if(a.length!==4||a.some(x=>!/^(0|[1-9]\d{0,2})$/.test(x)||Number(x)>255))return false;
 const [x,y,z]=a.map(Number);return x>0&&x<224&&x!==10&&x!==127&&!(x===100&&y>=64&&y<=127)&&!(x===169&&y===254)&&!(x===172&&y>=16&&y<=31)&&!(x===192&&(y===0||y===168||y===88&&z===99))&&!(x===198&&(y===18||y===19||y===51&&z===100))&&!(x===203&&y===0&&z===113);
}
function safeURL(raw:string,domain:string){
 const u=new URL(raw);if(u.protocol!=="https:"||u.port||u.username||u.password||u.hash||norm(u.hostname)!==domain||!/^([a-z0-9-]+\.)+[a-z]{2,}$/i.test(u.hostname)||/\.(local|internal|test|invalid|example|localhost)$/i.test(u.hostname)||raw.length>2048||/[<>\s\\@]/.test(raw))throw Error("unsafe_url");
 return u;
}
async function pinned(u:URL,limit:number){
 let ips:string[];
 try{ips=await Promise.race([Deno.resolveDns(u.hostname,"A"),new Promise<never>((_,reject)=>setTimeout(()=>reject(Error("dns_timeout")),3000))]);}
 catch(e){throw Error(e instanceof Error&&e.message==="dns_timeout"?"dns_timeout":"dns_unavailable");}
 if(!Array.isArray(ips)||ips.length===0||ips.some(x=>!publicIP(x)))throw Error("unsafe_dns");
 const ip=ips[0],deadline=Date.now()+6000;
 let conn:Deno.Conn|null=null,tls:Deno.TlsConn|null=null,timer:number|undefined,expired=false;
 const cleanup=()=>{try{tls?.close();}catch{}try{conn?.close();}catch{}};
 const timeout=new Promise<never>((_,reject)=>{timer=setTimeout(()=>{expired=true;cleanup();reject(Error("timeout"));},6000);});
 const work=async()=>{
  try{
   conn=await Deno.connect({hostname:ip,port:443,transport:"tcp"});
   if(expired){cleanup();throw Error("timeout");}
   if(conn.remoteAddr.transport!=="tcp"||conn.remoteAddr.hostname.replace(/^::ffff:/,"")!==ip)throw Error("pin_unverified");
   try{tls=await Deno.startTls(conn,{hostname:u.hostname});conn=null;if(expired){cleanup();throw Error("timeout");}await tls.handshake();}
   catch{throw Error("tls_unavailable");}
   if(tls.remoteAddr.transport!=="tcp"||tls.remoteAddr.hostname.replace(/^::ffff:/,"")!==ip)throw Error("pin_unverified");
   // SNI and default CA trust are bound to the requested host, not the IP.
   const req=new TextEncoder().encode("GET "+u.pathname+u.search+" HTTP/1.1\r\nHost: "+u.hostname+"\r\nUser-Agent: "+UA+"\r\nAccept: text/html,text/plain,application/xhtml+xml\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n");
   for(let at=0;at<req.length;){const n=await tls.write(req.subarray(at));if(n<=0)throw Error("transport");at+=n;}
   const chunks:Uint8Array[]=[];let n=0,headerEnd=-1,head="";
   const chunk=new Uint8Array(16384);let status=0,type="",retry=0,encoding="identity",transfer="",length:number|null=null;
   const join=(xs:Uint8Array[],total:number)=>{const b=new Uint8Array(total);let at=0;for(const x of xs){b.set(x,at);at+=x.length;}return b;};
   while(Date.now()<deadline){
    const count=await tls.read(chunk);if(count===null)break;if(count===0)continue;
    n+=count;if(n>limit+131072)throw Error("size");chunks.push(chunk.slice(0,count));
    if(headerEnd<0){
     const b=join(chunks,n);for(let i=0;i+3<b.length;i++)if(b[i]===13&&b[i+1]===10&&b[i+2]===13&&b[i+3]===10){headerEnd=i+4;break;}
     if(headerEnd<0){if(n>32768)throw Error("size");continue;}
     if(headerEnd>32768)throw Error("size");
     head=DEC.decode(b.subarray(0,headerEnd-4));
     const lines=head.split("\r\n"),m=lines.shift()?.match(/^HTTP\/1\.[01] ([1-5]\d\d)(?: |$)/);if(!m)throw Error("transport");status=Number(m[1]);
     const headers=new Map<string,string>();
     for(const line of lines){const x=line.match(/^([!#$%&'*+.^_\x60|~0-9A-Za-z-]+):[ \t]*([^\r\n]*)$/);if(!x)throw Error("transport");const k=x[1].toLowerCase();if(["content-length","transfer-encoding","content-encoding","retry-after"].includes(k)&&headers.has(k))throw Error("transport");headers.set(k,x[2].trim());}
     type=headers.get("content-type")||"";encoding=(headers.get("content-encoding")||"identity").toLowerCase();transfer=(headers.get("transfer-encoding")||"").toLowerCase();
     const h=headers.get("retry-after")||"";const delta=/^\d+$/.test(h)?Number(h):Math.ceil((Date.parse(h)-Date.now())/1000);retry=Number.isFinite(delta)?Math.max(0,Math.min(2147483647,delta)):0;
     if(status!==200)return {status,body:"",bytes:0,retry,type};
     if(encoding!=="identity"||transfer!==""&&transfer!=="chunked")throw Error("oversize_or_encoding");
     if(headers.has("content-length")){const v=headers.get("content-length")!;if(!/^\d+$/.test(v)||transfer)throw Error("transport");length=Number(v);if(!Number.isSafeInteger(length)||length>limit)throw Error("size");}
    }
    if(length!==null&&n-headerEnd>=length)break;
   }
   if(headerEnd<0||expired)throw Error("transport");
   const data=join(chunks,n).subarray(headerEnd);let body:Uint8Array;
   if(transfer==="chunked"){
    const parts:Uint8Array[]=[];let at=0,total=0,done=false;
    while(at<data.length){
     let e=at;while(e+1<data.length&&!(data[e]===13&&data[e+1]===10)&&e-at<=1024)e++;
     if(e+1>=data.length||e-at>1024)throw Error("transport");
     const line=DEC.decode(data.subarray(at,e)),m=line.match(/^([0-9a-fA-F]{1,8})(?:;[^\r\n]{0,1000})?$/);if(!m)throw Error("transport");
     const size=parseInt(m[1],16);at=e+2;
     if(size===0){if(at+1>=data.length)throw Error("transport");done=true;break;}
     if(total+size>limit||at+size+2>data.length||data[at+size]!==13||data[at+size+1]!==10)throw Error("size");
     parts.push(data.subarray(at,at+size));total+=size;at+=size+2;
    }
    if(!done)throw Error("transport");body=join(parts,total);
   }else{if(length!==null&&data.length!==length)throw Error("transport");if(data.length>limit)throw Error("size");body=data;}
   return {status,body:DEC.decode(body),bytes:body.length,retry,type};
  }finally{cleanup();}
 };
 try{return await Promise.race([work(),timeout]);}finally{clearTimeout(timer);cleanup();}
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

function links(html:string,home:URL,domain:string){
 const feeds=new Set<string>(),policies=new Set<string>();
 const attr=(tag:string,name:string)=>{const m=new RegExp("\\b"+name+"\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))","i").exec(tag);return (m?.[1]??m?.[2]??m?.[3]??"").replace(/&amp;/gi,"&");};
 for(const m of html.matchAll(/<(?:link|a)\b[^>]{1,3000}>/gi)){
 const tag=m[0],raw=attr(tag,"href");if(!raw||raw.length>2048)continue;
 try{const u=new URL(raw,home);u.hash="";const checked=safeURL(u.href,domain);const path=checked.pathname.toLowerCase(),rel=attr(tag,"rel").toLowerCase(),type=attr(tag,"type").toLowerCase();
 if((/^<link\b/i.test(tag)&&rel.split(/\s+/).includes("alternate")&&/(?:rss|atom)\+xml/.test(type))||(/(?:rss|atom|feed)/.test(path)&&/\.(?:xml|rss|atom)$/.test(path))){if(feeds.size<12)feeds.add(checked.href);}
 if(/(?:copyright|terms-of-use|terms-and-conditions|legal-notice|website-policy|disclaimer|licen[cs]e|\/legal\/?$)/i.test(path)&&policies.size<12)policies.add(checked.href);
 }catch{continue;}
 }
 return {feeds:[...feeds],policies:[...policies]};
}
async function rpc(name:string,body:unknown){
 const b=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!b||!key)throw Error("config");
 const r=await fetch(b+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(7000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(body)});
 if(!r.ok){await r.body?.cancel();throw Error("rpc");}return await r.json();
}
async function probe(j:any){
 let state="retry",http:null|number=null,robots:null|number=null,feeds:string[]=[],policies:string[]=[],bytes=0,reason="transport",retry=0;
 try{
 const home=safeURL(j.website_url,j.domain);home.search="";
 const rb=await pinned(new URL(home.origin+"/robots.txt"),256000);robots=rb.status;retry=rb.retry;
 if(rb.status===429||rb.status>=500){state="retry";reason="robots_temporary";}
 else if(rb.status!==404&&(rb.status!==200||!robotsAllowed(rb.body,home.href))){state="restricted";reason="robots_or_access";}
 else{
 const r=await pinned(home,MAX);http=r.status;retry=Math.max(retry,r.retry);bytes=r.bytes;
 if(r.status===200&&/text\/html|application\/xhtml\+xml/i.test(r.type)){
 const result=links(r.body,home,j.domain);feeds=result.feeds;policies=result.policies;state=feeds.length?"feed_review":"no_feed";reason=feeds.length?"declared_feed_requires_rights_review":"no_declared_feed_on_checked_page";
 }else if(r.status===429||r.status>=500){state="retry";reason="temporary_http";}
 else{state="restricted";reason="access_redirect_or_non_html";}
 }
 }catch(e){const msg=e instanceof Error?e.message:"transport";state=["unsafe_url","unsafe_dns"].includes(msg)?"invalid":"retry";reason=(["unsafe_url","unsafe_dns","pin_unverified","dns_timeout","dns_unavailable","size","oversize_or_encoding","timeout","tls_unavailable"].includes(msg)||/^tls_E[A-Z0-9_]{2,50}$/.test(msg))?msg:"transport";}
 return rpc("news_probe_finish",{p_domain:j.domain,p_lease:j.lease,p_state:state,p_http:http,p_robots:robots,p_feeds:feeds,p_policies:policies,p_bytes:bytes,p_reason:reason,p_retry:retry});
}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return reply(405,{status:"method"});
 let token:string;try{const len=Number(req.headers.get("content-length")||0);if(len>1024)throw Error("size");const reader=req.body?.getReader();if(!reader)throw Error("body");let n=0,b="";try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>1024)throw Error("size");b+=DEC.decode(x.value,{stream:true});}}finally{await reader.cancel().catch(()=>{});}token=JSON.parse(b).token;if(typeof token!=="string"||!/^[a-f0-9]{64}$/.test(token))throw Error("auth");}catch{return reply(403,{status:"unauthorized"});}
 let jobs:any[];try{jobs=await rpc("news_probe_claim",{p_token:token});if(!Array.isArray(jobs)||jobs.length>8)throw Error("claim");}catch{return reply(403,{status:"unauthorized_or_unavailable"});}
 const results:any[]=[];for(let i=0;i<jobs.length;i+=4){results.push(...await Promise.allSettled(jobs.slice(i,i+4).map(probe)));}
 const counts:Record<string,number>={};for(const x of results){const k=x.status==="fulfilled"?String(x.value.status):"finish_failed";counts[k]=(counts[k]||0)+1;}
 return reply(counts.finish_failed?503:200,{claimed:jobs.length,counts});
});
