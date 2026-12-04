import "server-only";
import { lookup } from "node:dns/promises";
import { isIP, BlockList } from "node:net";
import { request } from "node:https";
import type { LookupAddress } from "node:dns";
const denied4=new BlockList(),denied6=new BlockList(),global6=new BlockList();
for(const [ip,bits] of [["0.0.0.0",8],["10.0.0.0",8],["100.64.0.0",10],["127.0.0.0",8],["169.254.0.0",16],["172.16.0.0",12],["192.0.0.0",24],["192.0.2.0",24],["192.88.99.0",24],["192.168.0.0",16],["198.18.0.0",15],["198.51.100.0",24],["203.0.113.0",24],["224.0.0.0",3]] as const)denied4.addSubnet(ip,bits,"ipv4");
global6.addSubnet("2000::",3,"ipv6");
for(const [ip,bits] of [["2001::",23],["2001:db8::",32],["2002::",16],["3fff::",20]] as const)denied6.addSubnet(ip,bits,"ipv6");
/** Fail closed on malformed, special-use, mapped/translated and non-global addresses. */
export function isPrivateAddress(ip:string):boolean{
 const family=isIP(ip);
 if(family===4)return denied4.check(ip,"ipv4");
 if(family===6)return !global6.check(ip,"ipv6")||denied6.check(ip,"ipv6");
 return true;
}
export class SsrfError extends Error {}
export async function resolvePublicUrl(raw:string,resolver: (hostname:string)=>Promise<LookupAddress[]>=host=>lookup(host,{all:true})){
 let url:URL;
 try{url=new URL(raw);}catch{throw new SsrfError("Invalid URL");}
 if(url.protocol!=="https:")throw new SsrfError("Only https URLs are allowed");
 if(url.username||url.password)throw new SsrfError("Credentials in URL are not allowed");
 if(url.port&&url.port!=="443")throw new SsrfError("Non-standard ports are not allowed");
 const host=url.hostname.replace(/^\[|\]$/g,"").replace(/\.$/,"");
 if(/^(localhost|.*\.local|.*\.internal|metadata\.google\.internal)$/i.test(host))throw new SsrfError("Internal host not allowed");
 const family=isIP(host);
 const addresses:LookupAddress[]=family?[{address:host,family}]:await resolver(host).catch(()=>{throw new SsrfError("DNS lookup failed");});
 if(!addresses.length||addresses.some(a=>isPrivateAddress(a.address)||isIP(a.address)!==a.family))throw new SsrfError("Resolved to a private or reserved address");
 return {url,address:addresses[0]};
}
export async function assertPublicUrl(raw:string):Promise<URL>{return (await resolvePublicUrl(raw)).url;}
/** A fresh TLS socket uses exactly the vetted IP; original hostname remains the
 * TLS SNI/certificate and HTTP host. No second DNS lookup or connection reuse. */
function pinnedRequest(url:URL,address:LookupAddress,signal:AbortSignal,maxBytes:number,headers:Record<string,string>){
 return new Promise<{status:number;headers:Headers;body:string}>((resolve,reject)=>{
  const req=request(url,{method:"GET",agent:false,family:address.family,autoSelectFamily:false,signal,
   lookup:(_host,_options,callback)=>callback(null,address.address,address.family),
   headers:{"User-Agent":"FXBrokerUpdatesBot/1.0 (+https://forexbrokerupdates.com/about)",Accept:"application/rss+xml, application/atom+xml, application/xml, text/xml, application/json;q=0.9, */*;q=0.5","Accept-Encoding":"identity",...headers}
  },res=>{
   const h=new Headers();for(const [k,v] of Object.entries(res.headers))if(v!==undefined)h.set(k,Array.isArray(v)?v.join(", "):String(v));
   const status=res.statusCode??500;
   if(status>=300&&status<400&&h.has("location")){res.destroy();resolve({status,headers:h,body:""});return;}
   if(Number(h.get("content-length")??0)>maxBytes){res.destroy();reject(new SsrfError("Response too large"));return;}
   if(h.has("content-encoding")&&h.get("content-encoding")!=="identity"){res.destroy();reject(new SsrfError("Unsupported response encoding"));return;}
   const chunks:Buffer[]=[];let size=0;
   res.on("data",(part:Buffer)=>{size+=part.length;if(size>maxBytes){res.destroy();reject(new SsrfError("Response too large"));return;}chunks.push(part);});
   res.on("error",reject);res.on("aborted",()=>reject(new SsrfError("Response interrupted")));
   res.on("end",()=>resolve({status,headers:h,body:Buffer.concat(chunks).toString("utf8")}));
  });
  req.on("error",reject);req.end();
 });
}
export async function safeFetch(raw:string,opts:{timeoutMs?:number;maxBytes?:number;headers?:Record<string,string>}={}){
 let current=raw;const signal=AbortSignal.timeout(opts.timeoutMs??10000);
 for(let hop=0;hop<4;hop++){
  signal.throwIfAborted();const {url,address}=await resolvePublicUrl(current);signal.throwIfAborted();
  const response=await pinnedRequest(url,address,signal,opts.maxBytes??2000000,opts.headers??{});
  if(response.status>=300&&response.status<400&&response.headers.has("location")){current=new URL(response.headers.get("location")!,url).href;continue;}
  return response;
 }
 throw new SsrfError("Too many redirects");
}
